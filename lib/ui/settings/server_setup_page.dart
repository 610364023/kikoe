import 'package:flutter/material.dart';

/// 服务器 / 账号设置页（占位）。
///
/// 由设置模块实现：服务器地址、登录/游客、连接测试、账号信息。
class ServerSetupPage extends StatefulWidget {
  const ServerSetupPage({super.key, this.firstRun = false});

  final bool firstRun;

  @override
  State<ServerSetupPage> createState() => _ServerSetupPageState();
}

class _ServerSetupPageState extends State<ServerSetupPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('服务器')),
      body: const Center(child: Text('服务器设置')),
    );
  }
}
