import 'package:flutter/material.dart';

/// 播放页（占位）。
///
/// 由播放模块实现：封面、歌词（VTT/LRC/ASR）、进度与 A-B 循环、
/// 队列管理、定时关闭、倍速、音量等。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('正在播放')),
      body: const Center(child: Text('播放器')),
    );
  }
}
