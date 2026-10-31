import 'package:flutter/material.dart';

/// 下载页（占位）。
///
/// 由下载模块实现：下载队列、已完成作品、离线播放、空间管理。
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('下载')),
      body: const Center(child: Text('下载')),
    );
  }
}
