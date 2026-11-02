import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/format_utils.dart';
import '../../data/models/collection.dart';
import '../../data/models/work.dart';
import '../../state/asr_state.dart';
import '../../state/auth_state.dart';
import '../../state/downloads_state.dart';
import '../../state/playback_list_state.dart';
import '../../state/search_state.dart';
import '../asr/asr_tasks_page.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
import '../settings/server_setup_page.dart';
import '../settings/settings_page.dart';

/// 档案页（底部导航第三个 Tab）。
///
/// 结构：
/// - 顶部账号卡片：头像 / 登录状态 / 用户名 / 服务器，登录或退出入口；
/// - 云端收藏同步状态与「立即同步」；
/// - 使用统计（收听时长 / 播放次数 / 收藏数 / 下载数）；
/// - 数据管理（存储占用 / 清理缓存 / 下载管理 / 数据导入导出）；
/// - 详细设置入口（外观、播放、歌词、翻译、下载、ASR、存储、关于）。
///
/// 视觉与全应用统一：毛玻璃 AppBar、页面渐变背景、16 圆角分组卡片、
/// 统一的左右 16 padding 与行高。
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    // 首帧后刷新一次存储统计（下载状态内部已有缓存，这里只是确保目录大小最新）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final downloads = context.read<DownloadsState>();
      if (downloads.isInitialized) {
        downloads.refresh();
      }
    });
  }

  // ---------------------------------------------------------------------------
  // 导航
  // ---------------------------------------------------------------------------

  Future<void> _openSettings() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  Future<void> _openServerSetup() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ServerSetupPage()));
  }

  Future<void> _openDownloads() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const DownloadsPage()));
  }

  Future<void> _openAsrTasks() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AsrTasksPage()));
  }

  // ---------------------------------------------------------------------------
  // 账号 / 云端
  // ---------------------------------------------------------------------------

  Future<void> _confirmLogout(AuthState auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: Text('确定要退出当前账号「${auth.user.name}」吗？退出后仍可匿名浏览与播放。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await auth.logout();
    if (!mounted) return;
    showSnack(context, '已退出登录');
  }

  Future<void> _syncFavorites(CollectionState collection) async {
    if (collection.isSyncingFavorites) return;
    if (!collection.canSyncFavorites) {
      showSnack(context, '登录后才能同步云端收藏', error: true);
      return;
    }
    await collection.syncFavorites();
    if (!mounted) return;
    final error = collection.favoritesSyncError;
    showSnack(context, error ?? '云端收藏已同步', error: error != null);
  }

  // ---------------------------------------------------------------------------
  // 数据
  // ---------------------------------------------------------------------------

  Future<void> _confirmClearCache(DownloadsState downloads) async {
    if (_clearingCache) return;
    final stats = downloads.storageStats;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清理缓存'),
        content: Text(
          '将清理音频播放缓存与歌词缓存（约 ${FormatUtils.bytes(stats.audioCacheBytes + stats.lyricsBytes)}），'
          '不会删除已下载的作品。确定继续吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清理'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _clearingCache = true);
    try {
      await downloads.clearAudioCache();
      await downloads.clearLyricsCache();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _clearingCache = false);
    await downloads.refresh();
    if (!mounted) return;
    showSnack(context, '缓存已清理');
  }

  Future<void> _exportData(CollectionState collection) async {
    final payload = <String, dynamic>{
      'app': AppInfo.appName,
      'version': AppInfo.version,
      'exportedAt': DateTime.now().toIso8601String(),
      'favorites': [for (final entry in collection.favorites) entry.toJson()],
      'playlists': [
        for (final playlist in collection.playlists) playlist.toJson(),
      ],
      'history': [for (final entry in collection.history) entry.toJson()],
    };
    final json = const JsonEncoder.withIndent('  ').convert(payload);

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('导出数据'),
        children: [
          ListTile(
            leading: const Icon(Icons.copy_all_outlined),
            title: const Text('复制到剪贴板'),
            subtitle: const Text('收藏 / 收藏夹 / 播放历史 JSON'),
            onTap: () => Navigator.of(dialogContext).pop('clipboard'),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt_rounded),
            title: const Text('保存为文件'),
            subtitle: const Text('写入应用文档目录'),
            onTap: () => Navigator.of(dialogContext).pop('file'),
          ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'clipboard') {
      try {
        await Clipboard.setData(ClipboardData(text: json));
      } catch (_) {
        if (!mounted) return;
        showSnack(context, '复制失败，请检查系统权限', error: true);
        return;
      }
      if (!mounted) return;
      showSnack(context, '已复制数据到剪贴板');
      return;
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final file = File('${dir.path}/kikoe-data-$stamp.json');
      await file.writeAsString(json, flush: true);
      if (!mounted) return;
      showSnack(context, '已导出到 ${file.path}');
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导出失败：$error', error: true);
    }
  }

  Future<void> _importData(CollectionState collection) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('导入数据'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '粘贴由「导出数据」生成的 JSON 内容。'
              '导入只会新增缺失的收藏 / 收藏夹 / 播放历史，不会删除现有数据；'
              '登录状态下收藏会同步到云端。',
              style: TextStyle(fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              maxLines: 8,
              minLines: 4,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                hintText:
                    '{"favorites": [...], "playlists": [...], "history": [...]}',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (raw == null || raw.isEmpty || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认导入'),
        content: const Text('将把备份中的收藏、收藏夹与播放历史合并到本机，是否继续？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final message = await _applyImport(collection, raw);
    if (!mounted) return;
    showSnack(context, message, error: message.startsWith('导入失败'));
  }

  Future<String> _applyImport(CollectionState collection, String raw) async {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return '导入失败：数据格式不正确';
      var favorites = 0;
      var playlists = 0;
      var history = 0;

      final favoriteItems = decoded['favorites'];
      if (favoriteItems is List) {
        for (final item in favoriteItems.whereType<Map>()) {
          final workJson = item['work'];
          if (workJson is! Map) continue;
          try {
            final work = Work.fromJson(Map<String, dynamic>.from(workJson));
            if (!collection.isFavorite(work.id)) {
              await collection.toggleFavorite(work);
              favorites++;
            }
          } catch (_) {}
        }
      }

      final playlistItems = decoded['playlists'];
      if (playlistItems is List) {
        for (final item in playlistItems.whereType<Map>()) {
          try {
            final name = (item['name'] ?? '导入收藏夹').toString();
            final created = await collection.createPlaylist(name);
            final works = item['works'];
            if (works is List) {
              for (final workJson in works.whereType<Map>()) {
                try {
                  await collection.addToPlaylist(
                    created.id,
                    Work.fromJson(Map<String, dynamic>.from(workJson)),
                  );
                } catch (_) {}
              }
            }
            playlists++;
          } catch (_) {}
        }
      }

      final historyItems = decoded['history'];
      if (historyItems is List) {
        for (final item in historyItems.whereType<Map>()) {
          try {
            await collection.recordHistory(
              HistoryEntry.fromJson(Map<String, dynamic>.from(item)),
            );
            history++;
          } catch (_) {}
        }
      }
      return '导入完成：收藏 $favorites · 收藏夹 $playlists · 历史 $history';
    } catch (error) {
      return '导入失败：$error';
    }
  }

  // ---------------------------------------------------------------------------
  // 统计
  // ---------------------------------------------------------------------------

  Duration _listenDuration(CollectionState collection) => Duration(
    milliseconds: collection.history.fold<int>(
      0,
      (sum, entry) => sum + (entry.positionMs > 0 ? entry.positionMs : 0),
    ),
  );

  String _formatListenDuration(Duration duration) {
    if (duration.inMinutes < 1) return '0 分钟';
    if (duration.inHours < 1) return '${duration.inMinutes} 分钟';
    final minutes = duration.inMinutes % 60;
    return minutes == 0
        ? '${duration.inHours} 小时'
        : '${duration.inHours} 小时 $minutes 分';
  }

  /// 档案页 ASR 任务入口的动态副标题。
  String _asrTasksSubtitle(AsrState asr) {
    if (asr.jobs.isEmpty) return '查看识别进度与历史';
    final active = asr.activeJobs.length;
    final done = asr.jobs.where((job) => job.isDone).length;
    return '进行中 $active 个 · 已完成 $done 个';
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auth = context.watch<AuthState>();
    final collection = context.watch<CollectionState>();
    final playbackList = context.watch<PlaybackListState>();
    final downloads = context.watch<DownloadsState>();
    final asr = context.watch<AsrState>();
    final stats = downloads.storageStats;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('档案'),
        actions: [
          IconButton(
            tooltip: '设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: RefreshIndicator(
          onRefresh: () async {
            await downloads.refresh();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              AppRadius.pagePadding,
              glassAppBarInset(context) + 8,
              AppRadius.pagePadding,
              32,
            ),
            children: [
              _AccountHeroCard(
                auth: auth,
                onLogin: _openServerSetup,
                onLogout: () => _confirmLogout(auth),
              ),
              const SizedBox(height: 18),
              _ProfileSection(
                title: '云端',
                subtitle: '收藏与收听进度同步',
                icon: Icons.cloud_outlined,
                children: [
                  _CloudSyncTile(
                    collection: collection,
                    onSync: () => _syncFavorites(collection),
                  ),
                  ListTile(
                    leading: const Icon(Icons.favorite_border_rounded),
                    title: const Text('本地内容'),
                    subtitle: Text(
                      '收藏 ${collection.favoriteCount} 条 · '
                      '收藏夹 ${collection.playlists.length} 个 · '
                      '播放历史 ${collection.history.length} 条',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _ProfileSection(
                title: '统计',
                subtitle: '基于本地播放与收藏记录',
                icon: Icons.insights_rounded,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _StatTile(
                                icon: Icons.headphones_rounded,
                                label: '收听时长',
                                value: _formatListenDuration(
                                  _listenDuration(collection),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatTile(
                                icon: Icons.play_circle_outline_rounded,
                                label: '播放次数',
                                value: '${playbackList.tracks.length}',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _StatTile(
                                icon: Icons.favorite_rounded,
                                label: '收藏',
                                value: '${collection.favoriteCount}',
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _StatTile(
                                icon: Icons.download_done_rounded,
                                label: '已下载作品',
                                value: '${downloads.downloadedWorks.length}',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _ProfileSection(
                title: '数据',
                subtitle: '存储占用、缓存与备份',
                icon: Icons.storage_rounded,
                children: [
                  ListTile(
                    leading: const Icon(Icons.pie_chart_outline_rounded),
                    title: const Text('存储占用'),
                    subtitle: Text(
                      '下载 ${FormatUtils.bytes(stats.downloadsBytes)} · '
                      '缓存 ${FormatUtils.bytes(stats.audioCacheBytes)} · '
                      '歌词 ${FormatUtils.bytes(stats.lyricsBytes)}',
                    ),
                    trailing: Text(
                      FormatUtils.bytes(stats.totalBytes),
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('清理缓存'),
                    subtitle: const Text('清理音频缓存与歌词缓存，不影响已下载作品'),
                    trailing: _clearingCache
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : TextButton(
                            onPressed: () => _confirmClearCache(downloads),
                            child: const Text('清理'),
                          ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: const Text('下载管理'),
                    subtitle: Text(
                      downloads.hasOngoingTasks
                          ? '进行中 ${downloads.ongoingTasks.length} 个任务'
                          : '已完成 ${downloads.downloadedWorks.length} 个作品',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _openDownloads,
                  ),
                  ListTile(
                    key: const Key('profile-asr-tasks'),
                    leading: const Icon(Icons.graphic_eq_rounded),
                    title: const Text('ASR 任务'),
                    subtitle: Text(_asrTasksSubtitle(asr)),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _openAsrTasks,
                  ),
                  ListTile(
                    leading: const Icon(Icons.ios_share_rounded),
                    title: const Text('导出数据'),
                    subtitle: const Text('导出收藏 / 收藏夹 / 播放历史备份'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _exportData(collection),
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('导入数据'),
                    subtitle: const Text('从备份 JSON 合并收藏 / 收藏夹 / 播放历史'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _importData(collection),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('详细设置'),
                  subtitle: const Text(
                    '外观 · 播放 · 歌词 · 翻译 · 下载 · ASR · 存储 · 关于',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _openSettings,
                ),
              ),
              const SizedBox(height: 24),
              Center(
                child: Text(
                  '${AppInfo.appName} v${AppInfo.version} · ${AppInfo.subtitle}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 账号卡片
// ---------------------------------------------------------------------------

class _AccountHeroCard extends StatelessWidget {
  const _AccountHeroCard({
    required this.auth,
    required this.onLogin,
    required this.onLogout,
  });

  final AuthState auth;
  final VoidCallback onLogin;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = auth.isLoggedIn
        ? auth.user.name
        : (auth.isGuest ? '游客账号' : '未登录');
    final status = auth.isLoggedIn
        ? '已登录 · 评分 / 收藏同步可用'
        : (auth.isGuest ? '游客登录 · 部分账号功能受限' : '匿名浏览 · 登录后可同步收藏与评分');
    final initial = auth.isLoggedIn && auth.user.name.isNotEmpty
        ? auth.user.name.characters.first.toUpperCase()
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
      decoration: BoxDecoration(
        borderRadius: AppRadius.radiusXl,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer.withValues(alpha: 0.85),
            scheme.surfaceContainerLow,
          ],
        ),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: scheme.primary.withValues(alpha: 0.16),
                child: initial != null
                    ? Text(
                        initial,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : Icon(
                        auth.isGuest
                            ? Icons.person_outline_rounded
                            : Icons.person_off_outlined,
                        color: scheme.primary,
                        size: 30,
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (auth.isLoggedIn)
                OutlinedButton(
                  onPressed: onLogout,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: scheme.error,
                    side: BorderSide(
                      color: scheme.error.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Text('退出'),
                )
              else
                FilledButton.tonal(onPressed: onLogin, child: const Text('登录')),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.dns_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  auth.serverUrl,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: onLogin,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('切换服务器'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 云端同步
// ---------------------------------------------------------------------------

class _CloudSyncTile extends StatelessWidget {
  const _CloudSyncTile({required this.collection, required this.onSync});

  final CollectionState collection;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final syncing = collection.isSyncingFavorites;
    final error = collection.favoritesSyncError;
    final canSync = collection.canSyncFavorites;
    final lastSyncedAt = collection.lastFavoritesSyncedAt;
    String subtitle;
    if (!canSync) {
      subtitle = '登录后可同步云端收藏与收听进度';
    } else if (syncing) {
      subtitle = '正在同步…';
    } else if (error != null) {
      subtitle = error;
    } else if (lastSyncedAt != null) {
      subtitle = '上次同步：${FormatUtils.relative(lastSyncedAt.toIso8601String())}';
    } else {
      subtitle = '尚未同步过，点击右侧立即同步';
    }
    return ListTile(
      leading: Icon(
        !canSync
            ? Icons.cloud_off_outlined
            : (error != null
                  ? Icons.cloud_off_rounded
                  : Icons.cloud_done_outlined),
        color: !canSync || error != null
            ? scheme.onSurfaceVariant
            : scheme.primary,
      ),
      title: const Text('云端收藏同步'),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: error != null && canSync ? scheme.error : null),
      ),
      trailing: syncing
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : FilledButton.tonal(
              onPressed: canSync ? onSync : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('立即同步'),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// 统计卡片
// ---------------------------------------------------------------------------

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: AppSurfaces.cardElevated(scheme),
        borderRadius: AppRadius.radiusMd,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: AppRadius.radiusSm,
            ),
            child: Icon(icon, size: 18, color: scheme.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 分组容器
// ---------------------------------------------------------------------------

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.icon,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: AppRadius.radiusSm,
                ),
                child: Icon(icon, size: 15, color: scheme.primary),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: _withDividers(children)),
        ),
      ],
    );
  }

  List<Widget> _withDividers(List<Widget> items) {
    if (items.length <= 1) return items;
    final result = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) {
        result.add(const Divider(height: 1, indent: 16, endIndent: 16));
      }
      result.add(items[i]);
    }
    return result;
  }
}
