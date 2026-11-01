import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_services.dart';
import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../core/utils/format_utils.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/auth.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/downloads_state.dart';
import '../asr/asr_settings_section.dart';
import '../common/states.dart';
import '../downloads/download_settings_section.dart';
import '../translation/translation_settings_section.dart';
import 'server_setup_page.dart';

/// 设置项统一的左右 padding（卡片内控件）。
const EdgeInsets _controlPadding = EdgeInsets.fromLTRB(16, 0, 16, 14);

/// 设置页：账号与服务器、外观、播放、歌词、翻译、下载、ASR、存储、关于。
///
/// 采用分组卡片式布局：带图标的分区标题 + 16 圆角卡片
/// （ListTile / SwitchListTile / 分段按钮），
/// 统一行高、左右 16 padding 与控件圆角，亮色 / 暗色自动适配；
/// 顶部 AppBar 使用高斯模糊（低端/无障碍降级为半透明纯色）。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 可选主题色（第一个为品牌色）。
  static const List<Color> _themeColors = [
    AppTheme.seed,
    Color(0xFFB8438C),
    Color(0xFF7C5CD6),
    Color(0xFF3D7EDB),
    Color(0xFF2E9E8F),
    Color(0xFF5D9C59),
    Color(0xFFE08A3C),
  ];

  /// 可选播放倍速。
  static const List<(double, String)> _playbackSpeeds = [
    (0.5, '0.5×'),
    (0.75, '0.75×'),
    (1.0, '1.0×'),
    (1.25, '1.25×'),
    (1.5, '1.5×'),
    (1.75, '1.75×'),
    (2.0, '2.0×'),
  ];

  bool _testingConnection = false;
  String? _latencyLabel;
  bool _connectionOk = false;

  bool _storageLoading = true;
  int _downloadBytes = 0;
  int _cacheBytes = 0;
  int _lyricBytes = 0;

  String _version = AppInfo.version;
  String _buildNumber = '';

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _refreshStorage();
  }

  // ---------------------------------------------------------------------------
  // 数据加载
  // ---------------------------------------------------------------------------

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version;
        _buildNumber = info.buildNumber;
      });
    } catch (_) {
      // 桌面 / 测试环境可能没有实现该插件，退回 pubspec 中声明的版本号。
    }
  }

  Future<void> _refreshStorage() async {
    final downloads = context.read<DownloadsState>();
    final services = context.read<AppServices>();
    var downloadBytes = 0;
    var cacheBytes = 0;
    var lyricBytes = 0;
    try {
      downloadBytes = downloads.totalBytes;
    } catch (_) {}
    try {
      cacheBytes = await downloads.audioCacheSize();
    } catch (_) {}
    try {
      lyricBytes = await services.lyricCache.sizeBytes();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _downloadBytes = downloadBytes;
      _cacheBytes = cacheBytes;
      _lyricBytes = lyricBytes;
      _storageLoading = false;
    });
  }

  // ---------------------------------------------------------------------------
  // 账号与服务器
  // ---------------------------------------------------------------------------

  Future<void> _openServerSetup() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const ServerSetupPage()));
    if (!mounted) return;
    // 服务器可能已切换，延迟结果不再有效。
    setState(() {
      _latencyLabel = null;
      _testingConnection = false;
    });
    await _refreshStorage();
  }

  Future<void> _testConnection(AuthState auth) async {
    if (_testingConnection) return;
    setState(() {
      _testingConnection = true;
      _latencyLabel = null;
    });
    final api = KikoeruApi(baseUrl: auth.serverUrl);
    final stopwatch = Stopwatch()..start();
    var ok = false;
    try {
      ok = await api.healthCheck();
    } catch (_) {}
    stopwatch.stop();
    api.dispose();
    if (!mounted) return;
    setState(() {
      _testingConnection = false;
      _connectionOk = ok;
      _latencyLabel = ok ? '${stopwatch.elapsedMilliseconds} ms' : '失败';
    });
    showSnack(
      context,
      ok ? '连接正常，延迟 ${stopwatch.elapsedMilliseconds} ms' : '无法连接当前服务器，请检查地址或网络',
      error: !ok,
    );
  }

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

  String _serverKindLabel(ServerKind kind) =>
      kind == ServerKind.asmrOne ? 'ASMR One 兼容服务器' : '自建 Kikoeru 服务器';

  ({String title, String subtitle, IconData icon}) _accountStatus(
    AuthState auth,
  ) {
    switch (auth.status) {
      case AuthStatus.initializing:
        return (
          title: '正在连接…',
          subtitle: '正在校验服务器地址与登录状态',
          icon: Icons.sync_rounded,
        );
      case AuthStatus.authenticated:
        return (
          title: '已登录',
          subtitle: '${auth.user.name} · ${_serverKindLabel(auth.serverKind)}',
          icon: Icons.verified_user_outlined,
        );
      case AuthStatus.guest:
        return (
          title: '游客登录',
          subtitle: '共享游客账号，评分 / 收藏等数据不独立',
          icon: Icons.person_outline_rounded,
        );
      case AuthStatus.unauthenticated:
        return (
          title: '未登录 · 匿名浏览',
          subtitle: '可浏览与播放，登录后可使用评分、收藏等账号功能',
          icon: Icons.public_rounded,
        );
    }
  }

  // ---------------------------------------------------------------------------
  // 存储 / 关于
  // ---------------------------------------------------------------------------

  Future<void> _clearCache() async {
    final downloads = context.read<DownloadsState>();
    final services = context.read<AppServices>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清理缓存'),
        content: const Text('将清除音频播放缓存与歌词缓存，不会删除已下载的作品。是否继续？'),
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
    final clearedBytes = _cacheBytes + _lyricBytes;
    setState(() => _storageLoading = true);
    try {
      await downloads.clearAudioCache();
    } catch (_) {}
    try {
      await services.lyricCache.clear();
    } catch (_) {}
    if (!mounted) return;
    await _refreshStorage();
    if (!mounted) return;
    showSnack(context, '缓存已清理（${FormatUtils.bytes(clearedBytes)} → 0 B）');
  }

  Future<void> _openUrl(String raw) async {
    final uri = Uri.tryParse(raw);
    if (uri == null) {
      showSnack(context, '无法打开链接', error: true);
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) {
      showSnack(context, '无法打开链接：$raw', error: true);
    }
  }

  void _showCredits() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('致谢'),
        content: SingleChildScrollView(
          child: Text(
            'Kikoe 是一个非官方客户端，感谢以下项目与社区：\n\n'
            '· Kikoeru 服务端项目及所有自建服务器主人\n'
            '· ASMR One / asmr.one 提供的公开内容与接口\n'
            '· Flutter 与 Material Design 3\n'
            '· just_audio、audio_service、dio、provider、'
            'cached_network_image 等开源依赖\n\n'
            '本项目仅用于学习与个人使用，所有作品版权归原作者与社团所有。',
            style: Theme.of(
              dialogContext,
            ).textTheme.bodyMedium?.copyWith(height: 1.6),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void _showLicenses() {
    showLicensePage(
      context: context,
      applicationName: AppInfo.appName,
      applicationVersion: _version,
      applicationLegalese: 'Kikoe · Kikoeru 移动客户端\n基于 Flutter 构建，遵循各开源依赖的许可协议。',
    );
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettings>();
    final auth = context.watch<AuthState>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: const Text('设置'),
        actions: [
          IconButton(
            tooltip: '服务器与账号',
            onPressed: _openServerSetup,
            icon: const Icon(Icons.dns_outlined),
          ),
        ],
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppRadius.pagePadding,
            glassAppBarInset(context) + 8,
            AppRadius.pagePadding,
            32,
          ),
          children: [
            _buildAccountSection(context, auth),
            _buildAppearanceSection(context, settings),
            _buildPlaybackSection(context, settings),
            _buildLyricSection(context, settings),
            _SettingsSection(
              title: '翻译',
              subtitle: 'AI 翻译标题 / 文件名 / 台本 / 歌词（DeepSeek 或 Bing 免费）',
              icon: Icons.translate_rounded,
              children: [TranslationSettingsSection()],
            ),
            // 下载 / ASR 区块由对应模块实现，返回设置卡片内的 tile 片段。
            _SettingsSection(
              title: '下载',
              subtitle: '下载队列、并发与缓存策略',
              icon: Icons.download_outlined,
              children: [DownloadSettingsSection()],
            ),
            _SettingsSection(
              title: 'ASR 歌词',
              subtitle: '用语音识别为无字幕音轨生成歌词',
              icon: Icons.graphic_eq_rounded,
              children: [AsrSettingsSection()],
            ),
            _buildStorageSection(context),
            _buildAboutSection(context, auth),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountSection(BuildContext context, AuthState auth) {
    final scheme = Theme.of(context).colorScheme;
    final status = _accountStatus(auth);
    return _SettingsSection(
      title: '账号与服务器',
      icon: Icons.manage_accounts_outlined,
      children: [
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: const Text('服务器'),
          subtitle: Text(
            auth.serverUrl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _openServerSetup,
        ),
        ListTile(
          leading: Icon(status.icon),
          title: Text(status.title),
          subtitle: Text(status.subtitle),
          trailing: auth.isLoggedIn
              ? Chip(
                  label: Text(auth.user.group),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                )
              : null,
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: const Text('测试连接'),
          subtitle: const Text('检测当前服务器的响应延迟'),
          trailing: _testingConnection
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : Text(
                  _latencyLabel ?? '测试',
                  style: TextStyle(
                    color: _latencyLabel == null
                        ? scheme.primary
                        : (_connectionOk ? scheme.primary : scheme.error),
                    fontWeight: FontWeight.w600,
                  ),
                ),
          onTap: _testingConnection ? null : () => _testConnection(auth),
        ),
        if (auth.isLoggedIn)
          ListTile(
            leading: Icon(Icons.logout_rounded, color: scheme.error),
            title: Text('退出登录', style: TextStyle(color: scheme.error)),
            subtitle: const Text('退出后仍可匿名浏览与播放'),
            onTap: () => _confirmLogout(auth),
          )
        else
          ListTile(
            leading: const Icon(Icons.login_rounded),
            title: const Text('登录账号'),
            subtitle: const Text('评分、收藏、播放列表等功能需要登录'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _openServerSetup,
          ),
      ],
    );
  }

  Widget _buildAppearanceSection(BuildContext context, AppSettings settings) {
    final selectedColor = settings.seedColorValue;
    return _SettingsSection(
      title: '外观',
      icon: Icons.palette_outlined,
      children: [
        ListTile(
          leading: const Icon(Icons.contrast_rounded),
          title: const Text('主题模式'),
          subtitle: Text(_themeModeLabel(settings.themeMode)),
        ),
        Padding(
          padding: _controlPadding,
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('跟随系统')),
                ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (selection) {
                settings.themeMode = selection.first;
              },
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Text('主题色'),
          subtitle: const Text('选择喜欢的色调，影响整个应用的配色'),
        ),
        Padding(
          padding: _controlPadding,
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final color in _themeColors)
                _ColorChoice(
                  color: color,
                  label: color.toARGB32() == AppTheme.seed.toARGB32()
                      ? '品牌色'
                      : '色调 ${_themeColors.indexOf(color)}',
                  selected:
                      selectedColor == color.toARGB32() ||
                      (selectedColor == null &&
                          color.toARGB32() == AppTheme.seed.toARGB32()),
                  onTap: () {
                    settings.seedColorValue =
                        color.toARGB32() == AppTheme.seed.toARGB32()
                        ? null
                        : color.toARGB32();
                  },
                ),
            ],
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off_outlined),
          title: const Text('模糊 NSFW 封面'),
          subtitle: const Text('在公共场合浏览时遮挡成人作品封面'),
          value: settings.blurNsfwCovers,
          onChanged: (value) => settings.blurNsfwCovers = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.filter_alt_outlined),
          title: const Text('首页隐藏 R18'),
          subtitle: const Text('首页只展示全年龄作品'),
          value: settings.hideNsfwInHome,
          onChanged: (value) => settings.hideNsfwInHome = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('详情页标题默认显示原文'),
          subtitle: const Text('关闭时默认显示译文；单击详情页标题可临时切换语言'),
          value: settings.detailTitleShowOriginal,
          onChanged: (value) => settings.detailTitleShowOriginal = value,
        ),
        ListTile(
          leading: const Icon(Icons.folder_copy_outlined),
          title: const Text('详情页文件列表模式'),
          subtitle: Text(
            settings.detailFileMode == DetailFileMode.album
                ? '专辑模式：优先偏好格式与无 SE 列表，特典按目录树折叠展示'
                : '原始模式：完整原始目录树，不翻译并显示扩展名',
          ),
        ),
        Padding(
          padding: _controlPadding,
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<DetailFileMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: DetailFileMode.album, label: Text('专辑模式')),
                ButtonSegment(
                  value: DetailFileMode.original,
                  label: Text('原始模式'),
                ),
              ],
              selected: {settings.detailFileMode},
              onSelectionChanged: (selection) =>
                  settings.detailFileMode = selection.first,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPlaybackSection(BuildContext context, AppSettings settings) {
    final quality = settings.preferLowQuality
        ? AudioQuality.compressed
        : AudioQuality.lossless;
    final speed = _nearestSpeed(settings.playbackSpeed);
    return _SettingsSection(
      title: '播放',
      icon: Icons.play_circle_outline_rounded,
      children: [
        ListTile(
          leading: const Icon(Icons.graphic_eq_rounded),
          title: const Text('音质偏好'),
          subtitle: Text(
            settings.preferLowQuality ? '压缩音质，更省流量（适合移动网络）' : '原声音质，音质最佳但流量更大',
          ),
        ),
        Padding(
          padding: _controlPadding,
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<AudioQuality>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: AudioQuality.lossless, label: Text('原声')),
                ButtonSegment(
                  value: AudioQuality.compressed,
                  label: Text('压缩'),
                ),
              ],
              selected: {quality},
              onSelectionChanged: (selection) {
                settings.preferLowQuality =
                    selection.first == AudioQuality.compressed;
              },
            ),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.skip_next_rounded),
          title: const Text('自动连播'),
          subtitle: const Text('当前曲目播放结束后自动播放下一首'),
          value: settings.autoPlayNext,
          onChanged: (value) => settings.autoPlayNext = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('播放页标题显示译文'),
          subtitle: const Text('曲目名与作品名优先显示翻译后的文本'),
          value: settings.playerTitleTranslation,
          onChanged: (value) => settings.playerTitleTranslation = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('通知栏歌词'),
          subtitle: const Text('在系统通知中显示当前播放的歌词'),
          value: settings.showLyricInNotification,
          onChanged: (value) => settings.showLyricInNotification = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.screen_lock_portrait_outlined),
          title: const Text('保持屏幕常亮'),
          subtitle: const Text('播放时防止屏幕自动熄灭'),
          value: settings.keepScreenOn,
          onChanged: (value) => settings.keepScreenOn = value,
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: const Text('播放速度'),
          subtitle: const Text('打开播放器时使用的默认倍速'),
          trailing: DropdownButton<double>(
            value: speed,
            isDense: true,
            underline: const SizedBox.shrink(),
            borderRadius: BorderRadius.circular(12),
            items: [
              for (final speed in _playbackSpeeds)
                DropdownMenuItem(value: speed.$1, child: Text(speed.$2)),
            ],
            onChanged: (value) {
              if (value != null) settings.playbackSpeed = value;
            },
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.bedtime_outlined),
          title: const Text('定时淡出'),
          subtitle: const Text('定时关闭时让音量逐渐降低，避免突然中断'),
          value: settings.sleepFadeOut,
          onChanged: (value) => settings.sleepFadeOut = value,
        ),
      ],
    );
  }

  Widget _buildLyricSection(BuildContext context, AppSettings settings) {
    final scheme = Theme.of(context).colorScheme;
    final fontSize = settings.lyricFontSize.clamp(12.0, 28.0);
    return _SettingsSection(
      title: '歌词',
      icon: Icons.lyrics_outlined,
      children: [
        ListTile(
          leading: const Icon(Icons.format_size_rounded),
          title: const Text('歌词字号'),
          subtitle: const Text('播放页与全屏歌词的字号，12 – 28'),
          trailing: Text(
            '${fontSize.round()}',
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Slider(
            value: fontSize,
            min: 12,
            max: 28,
            divisions: 16,
            label: '${fontSize.round()}',
            onChanged: (value) => settings.lyricFontSize = value,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '示例歌词：声音就在耳边',
              textAlign: settings.lyricCenter
                  ? TextAlign.center
                  : TextAlign.left,
              style: TextStyle(
                fontSize: fontSize,
                height: 1.5,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.format_align_center_rounded),
          title: const Text('歌词居中'),
          subtitle: const Text('关闭后歌词左对齐显示'),
          value: settings.lyricCenter,
          onChanged: (value) => settings.lyricCenter = value,
        ),
      ],
    );
  }

  Widget _buildStorageSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SettingsSection(
      title: '存储',
      icon: Icons.storage_rounded,
      children: [
        ListTile(
          leading: const Icon(Icons.download_done_rounded),
          title: const Text('已下载作品'),
          subtitle: const Text('下载到本地的音频与字幕'),
          trailing: Text(
            FormatUtils.bytes(_downloadBytes),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.audiotrack_rounded),
          title: const Text('音频缓存'),
          subtitle: const Text('边听边缓存产生的临时文件'),
          trailing: Text(
            FormatUtils.bytes(_cacheBytes),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.subtitles_outlined),
          title: const Text('歌词缓存'),
          subtitle: const Text('已下载的字幕与 ASR 生成的歌词'),
          trailing: Text(
            FormatUtils.bytes(_lyricBytes),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        if (_storageLoading)
          const Padding(
            padding: _controlPadding,
            child: LinearProgressIndicator(minHeight: 2),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _storageLoading ? null : _refreshStorage,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('刷新'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _storageLoading ? null : _clearCache,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                  label: const Text('清理缓存'),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: _controlPadding,
          child: Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '清理缓存不会删除已下载的作品；下载管理请前往「下载」页。',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAboutSection(BuildContext context, AuthState auth) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final versionText = _buildNumber.isEmpty
        ? 'v$_version'
        : 'v$_version ($_buildNumber)';
    return _SettingsSection(
      title: '关于',
      icon: Icons.info_outline_rounded,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    colors: [AppTheme.seed, Color(0xFFB8438C)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Icon(
                  Icons.headphones_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppInfo.appName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppInfo.subtitle,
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
        ListTile(
          leading: const Icon(Icons.tag_rounded),
          title: const Text('版本'),
          trailing: Text(
            versionText,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('当前服务器'),
          subtitle: Text(
            auth.serverUrl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
          onTap: () => _openUrl(auth.serverUrl),
        ),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: const Text('ASMR One 官网'),
          subtitle: const Text(AppInfo.asmrOneUrl),
          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
          onTap: () => _openUrl(AppInfo.asmrOneUrl),
        ),
        ListTile(
          leading: const Icon(Icons.code_rounded),
          title: const Text('Kikoeru 服务端项目'),
          subtitle: const Text('自建服务器 / 接口文档'),
          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
          onTap: () => _openUrl(AppInfo.projectUrl),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('开源许可'),
          subtitle: const Text('查看三方依赖的许可协议'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _showLicenses,
        ),
        ListTile(
          leading: const Icon(Icons.favorite_border_rounded),
          title: const Text('致谢'),
          subtitle: const Text('感谢 Kikoeru 与 ASMR One 社区'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _showCredits,
        ),
      ],
    );
  }

  String _themeModeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return '跟随系统（默认）';
      case ThemeMode.light:
        return '始终使用浅色主题';
      case ThemeMode.dark:
        return '始终使用深色主题';
    }
  }

  double _nearestSpeed(double value) {
    for (final speed in _playbackSpeeds) {
      if ((speed.$1 - value).abs() < 0.001) return speed.$1;
    }
    return 1.0;
  }
}

/// 设置分区：带图标的分区标题 + 16 圆角卡片。
///
/// 所有分区共用同一套 padding / 圆角 / 标题排版，避免设置页各分组间距不一致。
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.children,
    required this.icon,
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
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
      ),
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

/// 主题色圆点。
class _ColorChoice extends StatelessWidget {
  const _ColorChoice({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2.4,
            ),
          ),
          child: selected
              ? const Icon(Icons.check_rounded, size: 20, color: Colors.white)
              : null,
        ),
      ),
    );
  }
}
