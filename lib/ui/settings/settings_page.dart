import 'package:flutter/material.dart';

import '../downloads/download_settings_section.dart';
import 'server_setup_page.dart';

/// 设置页（占位）。
///
/// 由设置模块实现：账号/服务器、外观、播放、歌词、下载、缓存、ASR、关于。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: const Text('服务器'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ServerSetupPage()),
            ),
          ),
          const DownloadSettingsSection(),
        ],
      ),
    );
  }
}

