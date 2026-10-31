import 'package:flutter/material.dart';

import '../../data/models/work.dart';

/// 作品详情页（占位）。
///
/// 由作品模块实现：封面大图、信息、标签、声优、多语言版本、曲目树、
/// 播放/下载/收藏/加入队列等操作。
class WorkDetailPage extends StatefulWidget {
  const WorkDetailPage({super.key, required this.work});

  final Work work;

  @override
  State<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends State<WorkDetailPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.work.workNo)),
      body: const Center(child: Text('作品详情')),
    );
  }
}
