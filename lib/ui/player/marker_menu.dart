import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/models/playback_marker.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';
import 'player_sheet_style.dart';

/// 长按 A-B 按钮：按当前标记状态决定动作。
///
/// - 已标记 A、未标记 B：命名并保存「标记点」；
/// - 已标记 A + B：命名并保存「标记时间段」；
/// - 初始状态：由播放页打开标记列表弹层（[onOpenManager] 通常指向
///   [showMarkerManagerSheet]）。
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

/// 打开「播放标记」底部弹层（暗色玻璃样式，不替换播放页主体）。
Future<void> showMarkerManagerSheet(
  BuildContext context,
  PlaybackController controller,
) {
  return showPlayerGlassSheet<void>(
    context,
    builder: (_) => _MarkerManagerSheet(controller: controller),
  );
}

/// 标记弹层外壳：标题栏 + 受高度约束的标记列表内容。
///
/// 列表最大高度为屏幕 72%（不占满全屏），最小 320，内部自行滚动。
class _MarkerManagerSheet extends StatelessWidget {
  const _MarkerManagerSheet({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        key: const Key('marker-panel-sheet'),
        constraints: BoxConstraints(
          minHeight: 320,
          maxHeight: math.max(320.0, screenHeight * 0.72),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlayerSheetHeader(
              title: '播放标记',
              closeKey: const Key('marker-panel-close'),
            ),
            Flexible(child: MarkerManagerPanel(controller: controller)),
          ],
        ),
      ),
    );
  }
}

/// 标记列表内容：计数 / 导出 / 清除操作行 + 可滚动标记列表。
///
/// 保留 `marker-panel` 容器 key；既可作为底部弹层内容，也可嵌入其他容器
/// （需要高度受约束的场景）。空态文案 `暂无播放标记` 保持不变。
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
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 12, 0),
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
              if (total == 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 22, 24, 40),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.flag_outlined,
                        size: 26,
                        color: Colors.white24,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '暂无播放标记',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white54,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '播放中长按 A-B 按钮可命名保存标记',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.white30,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Flexible(
                  child: ListView(
                    key: const Key('marker-panel-list'),
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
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
        softWrap: true,
        style: theme.textTheme.labelSmall?.copyWith(
          color: Colors.white38,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// 单个标记行：点击跳转/循环；长按弹出重命名、删除操作；行尾快捷按钮保留。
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
      onLongPress: () => unawaited(_showItemActions(context)),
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
                    softWrap: true,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white,
                      fontSize: 14.5,
                    ),
                  ),
                  Text(
                    subtitle,
                    softWrap: true,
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

  /// 长按标记行：暗色玻璃操作弹层（重命名 / 删除）。
  Future<void> _showItemActions(BuildContext context) async {
    final action = await showPlayerGlassSheet<_MarkerItemAction>(
      context,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
                child: Text(
                  marker.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                  ),
                ),
              ),
              ListTile(
                key: Key('marker-item-action-rename-${marker.id}'),
                leading: const Icon(Icons.edit_outlined, size: 20),
                title: const Text('重命名'),
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(_MarkerItemAction.rename),
              ),
              ListTile(
                key: Key('marker-item-action-delete-${marker.id}'),
                leading: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: Colors.white70,
                ),
                title: const Text('删除'),
                onTap: () => Navigator.of(
                  sheetContext,
                ).pop(_MarkerItemAction.delete),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!context.mounted) return;
    switch (action) {
      case _MarkerItemAction.rename:
        await _rename(context);
      case _MarkerItemAction.delete:
        await _delete(context);
      case null:
        break;
    }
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

enum _MarkerItemAction { rename, delete }
