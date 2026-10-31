import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../app_services.dart';
import '../../data/models/collection.dart';
import '../../data/models/track.dart';
import '../../data/models/work.dart';
import '../../state/downloads_state.dart';
import '../../state/playback/playback_controller.dart';
import '../common/states.dart';

/// 作品详情页可复用的播放 / 下载 / 队列操作。
///
/// 这些函数只依赖公共 Provider（PlaybackController / DownloadsState / AppServices），
/// 因此详情头部、AppBar 菜单、曲目行都可以直接调用，避免各自重复实现。

/// 播放整个作品。
Future<void> playWork(
  BuildContext context,
  Work work,
  List<PlayableTrack> tracks, {
  bool shuffle = false,
}) async {
  if (tracks.isEmpty) {
    showSnack(context, '暂无可播放曲目');
    return;
  }
  final playback = context.read<PlaybackController>();
  final startIndex =
      shuffle ? math.Random().nextInt(tracks.length) : 0;
  try {
    await playback.playWork(
      work,
      tracks,
      startIndex: startIndex,
      shuffle: shuffle,
    );
  } catch (e) {
    if (context.mounted) showSnack(context, '播放失败：$e', error: true);
    return;
  }
  if (!context.mounted) return;
  showSnack(
    context,
    shuffle
        ? '随机播放：${tracks[startIndex].title}'
        : '开始播放《${work.title}》',
  );
}

/// 从指定曲目开始播放。
Future<void> playTrackAt(
  BuildContext context,
  Work work,
  List<PlayableTrack> tracks,
  int index,
) async {
  if (tracks.isEmpty) {
    showSnack(context, '暂无可播放曲目');
    return;
  }
  final startIndex = index.clamp(0, tracks.length - 1);
  final playback = context.read<PlaybackController>();
  try {
    await playback.playWork(work, tracks, startIndex: startIndex);
  } catch (e) {
    if (context.mounted) showSnack(context, '播放失败：$e', error: true);
    return;
  }
  if (!context.mounted) return;
  showSnack(context, '开始播放：${tracks[startIndex].title}');
}

/// 从播放历史继续播放（尽量定位到上次的曲目与进度）。
Future<void> continueFromHistory(
  BuildContext context,
  Work work,
  List<PlayableTrack> tracks,
  HistoryEntry entry,
) async {
  if (tracks.isEmpty) {
    showSnack(context, '暂无可播放曲目');
    return;
  }
  var startIndex = entry.trackIndex.clamp(0, tracks.length - 1);
  final byKey = tracks.indexWhere((t) => t.key == entry.trackKey);
  if (byKey >= 0) startIndex = byKey;
  final playback = context.read<PlaybackController>();
  try {
    await playback.playWork(work, tracks, startIndex: startIndex);
    if (entry.positionMs > 0) {
      try {
        await playback.seek(Duration(milliseconds: entry.positionMs));
      } catch (_) {
        // 部分实现可能在加载完成前不支持 seek，忽略即可。
      }
    }
  } catch (e) {
    if (context.mounted) showSnack(context, '播放失败：$e', error: true);
    return;
  }
  if (!context.mounted) return;
  showSnack(context, '继续播放：${entry.trackTitle}');
}

/// 下载整个作品。
Future<void> downloadWork(
  BuildContext context,
  Work work,
  List<PlayableTrack> tracks,
) async {
  if (tracks.isEmpty) {
    showSnack(context, '暂无可下载曲目');
    return;
  }
  final downloads = context.read<DownloadsState>();
  final settings = context.read<AppServices>().settings;
  try {
    await downloads.downloadWork(
      work,
      tracks,
      includeSubtitle: settings.downloadSubtitles,
    );
  } catch (e) {
    if (context.mounted) showSnack(context, '下载失败：$e', error: true);
    return;
  }
  if (!context.mounted) return;
  showSnack(context, '已加入下载队列（${tracks.length} 首）');
}

/// 取消该作品全部进行中的下载。
Future<void> cancelWorkDownloads(BuildContext context, int workId) async {
  final downloads = context.read<DownloadsState>();
  final tasks = downloads.tasks
      .where((t) => t.workId == workId && t.status.isActive)
      .toList();
  if (tasks.isEmpty) {
    showSnack(context, '没有进行中的下载');
    return;
  }
  for (final task in tasks) {
    await downloads.cancelTask(task.id);
  }
  if (!context.mounted) return;
  showSnack(context, '已取消 ${tasks.length} 个下载任务');
}

/// 把作品加入播放队列（[next] 为 true 时插到下一首）。
Future<void> enqueueWorkTracks(
  BuildContext context,
  Work work,
  List<PlayableTrack> tracks, {
  required bool next,
}) async {
  if (tracks.isEmpty) {
    showSnack(context, '暂无可播放曲目');
    return;
  }
  final playback = context.read<PlaybackController>();
  try {
    await playback.enqueueWork(work, tracks, next: next);
  } catch (e) {
    if (context.mounted) showSnack(context, '操作失败：$e', error: true);
    return;
  }
  if (!context.mounted) return;
  showSnack(context, next ? '已插入到下一首播放' : '已加入播放队列');
}
