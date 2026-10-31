import 'package:flutter/material.dart';

import '../../data/models/track.dart';
import '../../data/models/work.dart';

/// 打开 ASR 歌词生成面板（由 ASR 模块实现）。
///
/// 其他页面（作品详情、播放器）通过该函数触发歌词生成。
Future<void> showAsrSheet(
  BuildContext context, {
  required Work work,
  required PlayableTrack track,
}) async {
  return;
}
