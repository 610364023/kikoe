import 'package:flutter/material.dart';

/// 收藏页（占位）。
///
/// 由作品模块实现：收藏列表、本地歌单、播放历史。
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key});

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('收藏')),
      body: const Center(child: Text('收藏')),
    );
  }
}
