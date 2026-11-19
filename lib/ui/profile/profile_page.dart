import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/format_utils.dart';
import '../../services/backup/backup_service.dart';
import '../../services/markers/marker_store.dart';
import '../../state/app_settings.dart';
import '../../state/asr_state.dart';
import '../../state/auth_state.dart';
import '../../state/downloads_state.dart';
import '../../state/playback_list_state.dart';
import '../../state/search_state.dart';
import '../asr/asr_tasks_page.dart';
import '../common/cloud_sync_status_icon.dart';
import '../common/states.dart';
import '../downloads/downloads_page.dart';
import '../settings/server_setup_page.dart';
import '../settings/settings_page.dart';

/// 档案页（底部导航第三个 Tab）。
///
/// 重做后是一条干净的纵向滚动流：
/// 1. **账号卡**：头像 + 名称 / 状态 + 登录 / 退出，不再使用大面积 hero；
/// 2. **统计**：四项一行的紧凑数据条（收听时长 / 播放次数 / 收藏 / 已下载作品）；
/// 3. **我的内容**：下载管理 / ASR 任务 / 本地内容 / 导出 / 导入；
/// 4. **数据**：存储占用（下载 / 缓存 / 歌词细分）与清理缓存；
/// 5. **详细设置**单行入口 + 页脚版本。
///
/// 云端同步只在毛玻璃 AppBar 右侧保留状态图标，不再占用独立区块；各分组
/// 只保留标题，不再堆叠灰色说明文字。视觉沿用页面渐变背景、18 圆角卡片与
/// 细描边，颜色全部取自 [ColorScheme]。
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

  BackupService _backupService(CollectionState collection) => BackupService(
    collection: collection,
    markers: context.read<MarkerStore>(),
    settings: context.read<AppSettings>(),
  );

  Future<void> _exportData(CollectionState collection) async {
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('导出数据'),
        children: [
          ListTile(
            leading: const Icon(Icons.copy_all_outlined),
            title: const Text('复制到剪贴板'),
            subtitle: const Text('收藏 / 收藏夹 / 播放历史 / 标记 / 设置 JSON'),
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

    String json;
    try {
      json = await _backupService(collection).exportJson();
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导出失败：$error', error: true);
      return;
    }
    if (!mounted) return;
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
      final file = File('${dir.path}/kikoe-backup-$stamp.json');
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
              '导入只会新增缺失的收藏 / 收藏夹 / 历史 / 标记，并恢复设置；'
              '不会删除现有数据，也不会导入服务器地址或登录凭据。',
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
                hintText: '{"schema":2,"favorites":[...],"markers":[...]}',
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
        content: const Text('将把备份中的收藏、收藏夹、历史、标记与设置合并到本机，是否继续？'),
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
    try {
      final result = await _backupService(collection).importJson(raw);
      if (!mounted) return;
      final parts = <String>[
        '收藏 ${result.favorites}',
        '收藏夹 ${result.playlists}',
        '历史 ${result.history}',
        '标记 ${result.markers}',
        if (result.settingsApplied) '设置已恢复',
      ];
      showSnack(context, '导入完成：${parts.join(' · ')}');
    } on BackupException catch (error) {
      if (!mounted) return;
      showSnack(context, '导入失败：${error.message}', error: true);
    } catch (error) {
      if (!mounted) return;
      showSnack(context, '导入失败：$error', error: true);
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

  /// 档案页 ASR 任务入口的右侧动态值。
  ///
  /// 无任务时保留「查看识别进度与历史」作为引导文案；有任务时显示进度统计。
  String _asrTasksSubtitle(AsrState asr) {
    if (asr.jobs.isEmpty) return '查看识别进度与历史';
    final active = asr.activeJobs.length;
    final done = asr.jobs.where((job) => job.isDone).length;
    return '进行中 $active · 已完成 $done';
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
          const CloudSyncStatusIcon(),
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
              28,
            ),
            children: [
              _AccountCard(
                auth: auth,
                onLogin: _openServerSetup,
                onLogout: () => _confirmLogout(auth),
              ),
              const SizedBox(height: 18),
              const _SectionHeader(icon: Icons.insights_rounded, title: '统计'),
              const SizedBox(height: 8),
              _StatsCard(
                items: [
                  _StatItem(
                    label: '收听时长',
                    value: _formatListenDuration(_listenDuration(collection)),
                  ),
                  _StatItem(
                    label: '播放次数',
                    value: '${playbackList.tracks.length}',
                  ),
                  _StatItem(label: '收藏', value: '${collection.favoriteCount}'),
                  _StatItem(
                    label: '已下载作品',
                    value: '${downloads.downloadedWorks.length}',
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const _SectionHeader(
                icon: Icons.library_music_outlined,
                title: '我的内容',
              ),
              const SizedBox(height: 8),
              _GroupCard(
                children: [
                  _ProfileRow(
                    icon: Icons.download_outlined,
                    title: '下载管理',
                    value: downloads.hasOngoingTasks
                        ? '进行中 ${downloads.ongoingTasks.length} 个任务'
                        : '${downloads.downloadedWorks.length} 个作品',
                    valueColor: scheme.primary,
                    showChevron: true,
                    onTap: _openDownloads,
                  ),
                  _ProfileRow(
                    key: const Key('profile-asr-tasks'),
                    icon: Icons.graphic_eq_rounded,
                    title: 'ASR 任务',
                    value: _asrTasksSubtitle(asr),
                    valueColor: asr.jobs.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.primary,
                    showChevron: true,
                    onTap: _openAsrTasks,
                  ),
                  _ProfileRow(
                    icon: Icons.favorite_border_rounded,
                    title: '本地内容',
                    value:
                        '收藏 ${collection.favoriteCount} · 历史 ${collection.history.length}',
                    valueColor: scheme.primary,
                  ),
                  _ProfileRow(
                    icon: Icons.ios_share_rounded,
                    title: '导出数据',
                    showChevron: true,
                    onTap: () => _exportData(collection),
                  ),
                  _ProfileRow(
                    icon: Icons.file_download_outlined,
                    title: '导入数据',
                    showChevron: true,
                    onTap: () => _importData(collection),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const _SectionHeader(icon: Icons.storage_rounded, title: '数据'),
              const SizedBox(height: 8),
              _GroupCard(
                children: [
                  _ProfileRow(
                    icon: Icons.pie_chart_outline_rounded,
                    title: '存储占用',
                    secondary:
                        '下载 ${FormatUtils.bytes(stats.downloadsBytes)} · '
                        '缓存 ${FormatUtils.bytes(stats.audioCacheBytes)} · '
                        '歌词 ${FormatUtils.bytes(stats.lyricsBytes)}',
                    value: FormatUtils.bytes(stats.totalBytes),
                    valueColor: scheme.primary,
                  ),
                  _ProfileRow(
                    icon: Icons.cleaning_services_outlined,
                    title: '清理缓存',
                    trailing: _clearingCache
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.2),
                          )
                        : TextButton(
                            onPressed: () => _confirmClearCache(downloads),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                            ),
                            child: const Text('清理'),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _GroupCard(
                children: [
                  _ProfileRow(
                    icon: Icons.tune_rounded,
                    title: '详细设置',
                    showChevron: true,
                    onTap: _openSettings,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Center(
                child: Text(
                  '${AppInfo.appName} ${AppInfo.displayVersion} · ${AppInfo.subtitle}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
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
// 基础样式
// ---------------------------------------------------------------------------

/// 分组卡片圆角：按重设计规范使用 18dp。
const BorderRadius _cardRadius = BorderRadius.all(Radius.circular(18));

/// 分组卡片：主题卡片底色 + 细描边 + 18dp 圆角。
///
/// 用 [Material] 承载底色，保证内部 [InkWell] 的水波纹绘制在卡片之上。
class _SurfaceCard extends StatelessWidget {
  const _SurfaceCard({required this.child, this.padding = EdgeInsets.zero});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: AppSurfaces.card(scheme),
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: _cardRadius,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
      ),
      child: padding == EdgeInsets.zero
          ? child
          : Padding(padding: padding, child: child),
    );
  }
}

/// 分组标题：小面积浅色图标 + 13sp w700 标题，无灰色说明文字。
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 0, 2, 0),
      child: Row(
        children: [
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.xs),
            ),
            child: Icon(icon, size: 14, color: scheme.primary),
          ),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

/// 分组容器：在行之间插入细分割线，首尾不加线。
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(
          Divider(
            height: 1,
            thickness: 1,
            indent: 14,
            endIndent: 14,
            color: scheme.outlineVariant.withValues(alpha: 0.45),
          ),
        );
      }
      items.add(children[i]);
    }
    return _SurfaceCard(child: Column(children: items));
  }
}

// ---------------------------------------------------------------------------
// 账号卡片
// ---------------------------------------------------------------------------

/// 紧凑账号卡：头像 + 名称 / 状态 + 登录 / 退出。
class _AccountCard extends StatelessWidget {
  const _AccountCard({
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
    final loggedIn = auth.isLoggedIn;
    final name = loggedIn
        ? auth.user.name
        : (auth.isGuest ? '游客账号' : '未登录');
    final status = loggedIn
        ? '已登录 · 评分 / 收藏同步可用'
        : (auth.isGuest ? '游客浏览 · 部分功能受限' : '匿名浏览 · 登录后可同步');
    final initial = loggedIn && auth.user.name.isNotEmpty
        ? auth.user.name.characters.first.toUpperCase()
        : null;

    return _SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: scheme.primary.withValues(alpha: 0.14),
            child: initial != null
                ? Text(
                    initial,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  )
                : Icon(
                    auth.isGuest
                        ? Icons.person_outline_rounded
                        : Icons.person_off_outlined,
                    color: scheme.primary,
                    size: 22,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (loggedIn)
            TextButton(
              onPressed: onLogout,
              style: TextButton.styleFrom(
                foregroundColor: scheme.error,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              child: const Text('退出'),
            )
          else
            FilledButton.tonal(
              onPressed: onLogin,
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
              ),
              child: const Text('登录'),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 统计卡片
// ---------------------------------------------------------------------------

class _StatItem {
  const _StatItem({required this.label, required this.value});

  final String label;
  final String value;
}

/// 四项一行的紧凑统计条：上方粗体数值，下方小号标签，无说明文字。
class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.items});

  final List<_StatItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SurfaceCard(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 26,
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            Expanded(child: _StatCell(item: items[i])),
          ],
        ],
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.item});

  final _StatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            item.value,
            maxLines: 1,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.1,
              color: scheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 通用行
// ---------------------------------------------------------------------------

/// 紧凑入口行：20sp 前置图标 + 标题 +（可选）细分说明 / 右侧值 / 操作 / 箭头。
///
/// 行高最小 50，仅“存储占用”这类需要展示细分的行使用 [secondary]，其余入口
/// 不写灰色说明，右侧值统一 w600。
class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    super.key,
    required this.icon,
    required this.title,
    this.secondary,
    this.value,
    this.valueColor,
    this.trailing,
    this.onTap,
    this.showChevron = false,
  });

  final IconData icon;
  final String title;
  final String? secondary;
  final String? value;
  final Color? valueColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (secondary != null) ...[
                    const SizedBox(height: 1),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        secondary!,
                        maxLines: 1,
                        softWrap: false,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w400,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: valueColor ?? scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            if (showChevron) ...[
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
