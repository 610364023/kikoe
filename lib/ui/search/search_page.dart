import 'package:flutter/material.dart';

/// 搜索页（占位）。
///
/// 由浏览模块实现：关键词 / RJ 号搜索、结果网格、排序筛选、搜索历史。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('搜索')),
      body: const Center(child: Text('搜索')),
    );
  }
}
