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

// -----------------------------------------------------------------------------
// 布局常量：设置页所有分区共用同一套间距 / 圆角，避免各区块松紧不一致。
// -----------------------------------------------------------------------------

/// 行内左右内边距（所有设置行统一）。
const double _rowInset = 14;

/// 分区卡片圆角（比全局卡片 16 略圆，层次更轻）。
const BorderRadius _sectionRadius = BorderRadius.all(Radius.circular(18));

/// 分区之间的固定纵向间距。
const double _sectionGap = 16;

/// 分区标题（图标 + 标题）与卡片之间的间距。
const EdgeInsets _sectionHeaderPadding = EdgeInsets.fromLTRB(4, 0, 4, 8);

/// 卡片内操作按钮行的内边距。
const EdgeInsets _actionPadding = EdgeInsets.fromLTRB(_rowInset, 8, _rowInset, 12);

/// 行尾值的最大宽度：避免服务器地址 / Key 等长文本挤压标题。
const double _trailingValueMaxWidth = 150;

/// 设置页密度：整体字号略减、列表行更紧凑，降低长页面拥挤感。
///
/// 只作用于设置页（AppBar 与其它页面不受影响）：标题 14sp、行高约 50dp、
/// leading 图标 20dp；行间分割线统一为 0.6dp 低对比细线。
ThemeData _compactSettingsTheme(ThemeData base) {
  final text = base.textTheme;
  final scheme = base.colorScheme;
  final compactText = text.copyWith(
    bodyMedium: text.bodyMedium?.copyWith(fontSize: 13, height: 1.3),
    bodySmall: text.bodySmall?.copyWith(fontSize: 11.5, height: 1.25),
    labelLarge: text.labelLarge?.copyWith(fontSize: 12.5),
    labelMedium: text.labelMedium?.copyWith(fontSize: 11.5),
    labelSmall: text.labelSmall?.copyWith(fontSize: 10.5, height: 1.2),
  );
  return base.copyWith(
    textTheme: compactText,
    iconTheme: base.iconTheme.copyWith(size: 20),
    listTileTheme: base.listTileTheme.copyWith(
      dense: true,
      visualDensity: VisualDensity.compact,
      minTileHeight: 50,
      minVerticalPadding: 2,
      // 上下留白对称，标题块垂直居中（避免行内内容整体偏下/偏上）。
      contentPadding: const EdgeInsets.symmetric(
        horizontal: _rowInset,
        vertical: 2,
      ),
      titleAlignment: ListTileTitleAlignment.center,
      horizontalTitleGap: 12,
      minLeadingWidth: 20,
      titleTextStyle: compactText.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: scheme.onSurface,
      ),
      subtitleTextStyle: compactText.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant.withValues(alpha: 0.35),
      space: 0.6,
      thickness: 0.6,
    ),
  );
}

/// 设置页：账号与服务器、外观、播放、歌词、翻译、下载、ASR、存储、关于。
///
/// 采用紧凑的分组卡片布局：
/// - 每个分区 = 小圆角图标标题 + 18 圆角卡片，分区内各行用 0.6dp 细线分隔；
/// - 行高约 50dp、leading 图标 20dp、标题 14sp，状态 / 数据统一放行尾；
/// - 尽可能移除灰色说明文字，只保留必要的当前值（服务器、倍速、版本等）。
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

  ({String title, IconData icon}) _accountStatus(AuthState auth) {
    switch (auth.status) {
      case AuthStatus.initializing:
        return (title: '正在连接…', icon: Icons.sync_rounded);
      case AuthStatus.authenticated:
        return (
          title: '已登录 · ${auth.user.name}',
          icon: Icons.verified_user_outlined,
        );
      case AuthStatus.guest:
        return (title: '游客登录', icon: Icons.person_outline_rounded);
      case AuthStatus.unauthenticated:
        return (title: '未登录 · 匿名浏览', icon: Icons.public_rounded);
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
      body: Theme(
        data: _compactSettingsTheme(Theme.of(context)),
        child: Container(
          decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppRadius.pagePadding,
              glassAppBarInset(context) + 2,
              AppRadius.pagePadding,
              28,
            ),
            children: [
              _buildAccountSection(context, auth),
              _buildAppearanceSection(context, settings),
              _buildPlaybackSection(context, settings),
              _buildLyricSection(context, settings),
              _SettingsSection(
                title: '翻译',
                icon: Icons.translate_rounded,
                children: const [TranslationSettingsSection()],
              ),
              // 下载 / ASR 区块由对应模块实现，返回设置卡片内的 tile 片段。
              _SettingsSection(
                title: '下载',
                icon: Icons.download_outlined,
                children: const [DownloadSettingsSection()],
              ),
              _SettingsSection(
                title: 'ASR 歌词',
                icon: Icons.graphic_eq_rounded,
                children: const [AsrSettingsSection()],
              ),
              _buildStorageSection(context),
              _buildAboutSection(context, auth),
            ],
          ),
        ),
      ),
    );
  }

  /// 账号与服务器：一张紧凑卡片（状态 + 服务器 + 测试连接），不再堆叠说明文字。
  Widget _buildAccountSection(BuildContext context, AuthState auth) {
    final scheme = Theme.of(context).colorScheme;
    final status = _accountStatus(auth);
    return _SettingsSection(
      title: '账号与服务器',
      icon: Icons.manage_accounts_outlined,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.fromLTRB(_rowInset, 4, 8, 4),
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(status.icon, size: 21, color: scheme.primary),
          ),
          title: Text(
            status.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
          ),
          trailing: auth.isLoggedIn
              ? TextButton(
                  onPressed: () => _confirmLogout(auth),
                  child: Text(
                    '退出登录',
                    style: TextStyle(color: scheme.error),
                  ),
                )
              : TextButton(
                  onPressed: _openServerSetup,
                  child: const Text('登录'),
                ),
          onTap: _openServerSetup,
        ),
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: const Text('服务器'),
          trailing: _rowTrailingValue(context, auth.serverUrl, chevron: true),
          onTap: _openServerSetup,
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: const Text('测试连接'),
          trailing: _testingConnection
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              : _rowTrailingValue(
                  context,
                  _latencyLabel ?? '测试',
                  color: _latencyLabel == null
                      ? scheme.primary
                      : (_connectionOk ? scheme.primary : scheme.error),
                ),
          onTap: _testingConnection ? null : () => _testConnection(auth),
        ),
      ],
    );
  }

  /// 外观：主题模式 / 主题色 inline，隐私类开关去掉说明文字。
  Widget _buildAppearanceSection(BuildContext context, AppSettings settings) {
    final selectedColor = settings.seedColorValue;
    return _SettingsSection(
      title: '外观',
      icon: Icons.palette_outlined,
      children: [
        _stackedSettingRow(
          context,
          icon: Icons.contrast_rounded,
          title: '主题模式',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final mode in const <(ThemeMode, String)>[
                (ThemeMode.system, '跟随系统'),
                (ThemeMode.light, '浅色'),
                (ThemeMode.dark, '深色'),
              ])
                ChoiceChip(
                  key: ValueKey<String>('settings-theme-mode-${mode.$1.name}'),
                  label: Text(mode.$2),
                  selected: settings.themeMode == mode.$1,
                  showCheckmark: false,
                  onSelected: (_) => settings.themeMode = mode.$1,
                ),
            ],
          ),
        ),
        _stackedSettingRow(
          context,
          icon: Icons.color_lens_outlined,
          title: '主题色',
          child: Wrap(
            spacing: 0,
            runSpacing: 4,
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
          value: settings.blurNsfwCovers,
          onChanged: (value) => settings.blurNsfwCovers = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.filter_alt_outlined),
          title: const Text('首页隐藏 R18'),
          value: settings.hideNsfwInHome,
          onChanged: (value) => settings.hideNsfwInHome = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('详情页标题默认显示原文'),
          value: settings.detailTitleShowOriginal,
          onChanged: (value) => settings.detailTitleShowOriginal = value,
        ),
      ],
    );
  }

  /// 堆叠式设置行：标题单独一行，选项放在下一行并在窄屏自动换行。
  ///
  /// 「主题模式 / 主题色」的选项较宽，窄屏或大字体下放在 ListTile trailing
  /// 容易把标题挤成竖列；统一改为上下布局，Wrap 负责自动换行。
  Widget _stackedSettingRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_rowInset, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  /// 播放：音质 / 倍速 inline，其余为无说明的紧凑开关。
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
          trailing: SegmentedButton<AudioQuality>(
            showSelectedIcon: false,
            style: _segmentedButtonStyle,
            segments: const [
              ButtonSegment(value: AudioQuality.lossless, label: Text('原声')),
              ButtonSegment(value: AudioQuality.compressed, label: Text('压缩')),
            ],
            selected: {quality},
            onSelectionChanged: (selection) {
              settings.preferLowQuality =
                  selection.first == AudioQuality.compressed;
            },
          ),
        ),
        ListTile(
          leading: const Icon(Icons.speed_rounded),
          title: const Text('播放速度'),
          trailing: _compactDropdown<double>(
            context,
            value: speed,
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
          secondary: const Icon(Icons.skip_next_rounded),
          title: const Text('自动连播'),
          value: settings.autoPlayNext,
          onChanged: (value) => settings.autoPlayNext = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.translate_rounded),
          title: const Text('播放页标题显示译文'),
          value: settings.playerTitleTranslation,
          onChanged: (value) => settings.playerTitleTranslation = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('通知栏歌词'),
          value: settings.showLyricInNotification,
          onChanged: (value) => settings.showLyricInNotification = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.screen_lock_portrait_outlined),
          title: const Text('保持屏幕常亮'),
          value: settings.keepScreenOn,
          onChanged: (value) => settings.keepScreenOn = value,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.bedtime_outlined),
          title: const Text('睡眠模式淡出'),
          value: settings.sleepFadeOut,
          onChanged: (value) => settings.sleepFadeOut = value,
        ),
      ],
    );
  }

  /// 歌词：字号行 + 紧凑滑块 + 字号预览 + 居中开关。
  Widget _buildLyricSection(BuildContext context, AppSettings settings) {
    final scheme = Theme.of(context).colorScheme;
    final fontSize = settings.lyricFontSize.clamp(12.0, 28.0);
    return _SettingsSection(
      title: '歌词',
      icon: Icons.lyrics_outlined,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.format_size_rounded),
              title: const Text('歌词字号'),
              trailing: _rowTrailingValue(
                context,
                '${fontSize.round()}',
                color: scheme.primary,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_rowInset, 0, _rowInset, 4),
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
              padding: const EdgeInsets.fromLTRB(_rowInset, 2, _rowInset, 12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: AppRadius.radiusMd,
                ),
                child: Text(
                  '示例歌词：声音就在耳边',
                  textAlign: settings.lyricCenter
                      ? TextAlign.center
                      : TextAlign.left,
                  style: TextStyle(
                    fontSize: fontSize,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
        SwitchListTile(
          secondary: const Icon(Icons.format_align_center_rounded),
          title: const Text('歌词居中'),
          value: settings.lyricCenter,
          onChanged: (value) => settings.lyricCenter = value,
        ),
      ],
    );
  }

  /// 存储：三行用量 + 一行操作，去掉缓存说明段落。
  Widget _buildStorageSection(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _SettingsSection(
      title: '存储',
      icon: Icons.storage_rounded,
      children: [
        ListTile(
          leading: const Icon(Icons.download_done_rounded),
          title: const Text('已下载作品'),
          trailing: _rowTrailingValue(
            context,
            FormatUtils.bytes(_downloadBytes),
            color: scheme.onSurface,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.audiotrack_rounded),
          title: const Text('音频缓存'),
          trailing: _rowTrailingValue(
            context,
            FormatUtils.bytes(_cacheBytes),
            color: scheme.onSurface,
          ),
        ),
        ListTile(
          leading: const Icon(Icons.subtitles_outlined),
          title: const Text('歌词缓存'),
          trailing: _rowTrailingValue(
            context,
            FormatUtils.bytes(_lyricBytes),
            color: scheme.onSurface,
          ),
        ),
        if (_storageLoading)
          Padding(
            padding: const EdgeInsets.fromLTRB(_rowInset, 4, _rowInset, 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: const LinearProgressIndicator(minHeight: 2),
            ),
          ),
        Padding(
          padding: _actionPadding,
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _storageLoading ? null : _refreshStorage,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('刷新'),
                  style: _compactButtonStyle,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _storageLoading ? null : _clearCache,
                  icon: const Icon(Icons.cleaning_services_outlined, size: 17),
                  label: const Text('清理缓存'),
                  style: _compactButtonStyle,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 关于：应用身份行 + 版本 / 服务器 / 开源信息，只保留标题与跳转。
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
        ListTile(
          contentPadding: const EdgeInsets.fromLTRB(_rowInset, 6, _rowInset, 6),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: const LinearGradient(
                colors: [AppTheme.seed, Color(0xFFB8438C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: const Icon(
              Icons.headphones_rounded,
              color: Colors.white,
              size: 21,
            ),
          ),
          title: Text(
            AppInfo.appName,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          trailing: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '版本',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Text(
                versionText,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: const Text('当前服务器'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: _trailingValueMaxWidth,
                ),
                child: Text(
                  auth.serverUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(
                Icons.open_in_new_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
          onTap: () => _openUrl(auth.serverUrl),
        ),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: const Text('ASMR One 官网'),
          trailing: Icon(
            Icons.open_in_new_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          onTap: () => _openUrl(AppInfo.asmrOneUrl),
        ),
        ListTile(
          leading: const Icon(Icons.code_rounded),
          title: const Text('Kikoeru 服务端项目'),
          trailing: Icon(
            Icons.open_in_new_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          onTap: () => _openUrl(AppInfo.projectUrl),
        ),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('开源许可'),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          onTap: _showLicenses,
        ),
        ListTile(
          leading: const Icon(Icons.favorite_border_rounded),
          title: const Text('致谢'),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          onTap: _showCredits,
        ),
      ],
    );
  }

  double _nearestSpeed(double value) {
    for (final speed in _playbackSpeeds) {
      if ((speed.$1 - value).abs() < 0.001) return speed.$1;
    }
    return 1.0;
  }
}

// -----------------------------------------------------------------------------
// 通用设置控件
// -----------------------------------------------------------------------------

/// 紧凑分段按钮样式：去掉额外触控留白，行高与设置行一致。
const ButtonStyle _segmentedButtonStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  textStyle: WidgetStatePropertyAll(
    TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
  ),
);

/// 紧凑按钮样式（存储等行的操作按钮）。
final ButtonStyle _compactButtonStyle = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: const WidgetStatePropertyAll(
    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  ),
);

/// 行尾当前值 / 状态文字（单行、省略、w600）。
Widget _rowTrailingValue(
  BuildContext context,
  String value, {
  bool chevron = false,
  Color? color,
}) {
  final scheme = Theme.of(context).colorScheme;
  final style = Theme.of(context).textTheme.labelMedium?.copyWith(
    color: color ?? scheme.onSurfaceVariant,
    fontWeight: FontWeight.w600,
  );
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _trailingValueMaxWidth),
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      ),
      if (chevron)
        Padding(
          padding: const EdgeInsets.only(left: 2),
          child: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}

/// 行尾紧凑下拉框（统一字号 / 无下划线 / 12 圆角菜单）。
Widget _compactDropdown<T>(
  BuildContext context, {
  required T value,
  required List<DropdownMenuItem<T>> items,
  required ValueChanged<T?> onChanged,
}) {
  final scheme = Theme.of(context).colorScheme;
  return DropdownButtonHideUnderline(
    child: DropdownButton<T>(
      value: value,
      isDense: true,
      borderRadius: AppRadius.radiusMd,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
      items: items,
      onChanged: onChanged,
    ),
  );
}

/// 设置分区：小圆角图标标题 + 18 圆角卡片，行间统一 0.6dp 细分割线。
///
/// 所有分区共用同一套标题排版 / 卡片圆角 / 行距，避免各区块间距不一致。
class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.title,
    required this.children,
    required this.icon,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: _sectionGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: _sectionHeaderPadding,
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(icon, size: 16, color: scheme.primary),
                ),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: AppSurfaces.card(scheme),
              borderRadius: _sectionRadius,
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.35),
                width: 0.8,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _withRowDividers(children),
            ),
          ),
        ],
      ),
    );
  }

  /// 行与行之间插入 0.6dp 低对比细线（DividerTheme 已统一颜色 / 粗细）。
  static List<Widget> _withRowDividers(List<Widget> children) {
    final rows = <Widget>[];
    for (var index = 0; index < children.length; index++) {
      if (index > 0) rows.add(const Divider());
      rows.add(children[index]);
    }
    return rows;
  }
}

/// 主题色圆点（紧凑 26dp，选中时描边 + 勾选）。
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
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: Container(
          width: 26,
          height: 26,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(
              color: selected ? scheme.onSurface : Colors.transparent,
              width: 2,
            ),
          ),
          child: selected
              ? Icon(
                  Icons.check_rounded,
                  size: 14,
                  // 浅色圆点用深色勾、深色圆点用白色勾：默认主题色是淡粉，
                  // 白勾在淡粉上对比度不足。
                  color:
                      ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.light
                      ? Colors.black87
                      : Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}
