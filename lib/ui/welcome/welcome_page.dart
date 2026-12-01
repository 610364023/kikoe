import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../services/asr/asr_filetrans_models.dart';
import '../../services/asr/asr_provider.dart';
import '../../services/translation/translation_controller.dart';
import '../../services/translation/translation_models.dart';
import '../../state/app_settings.dart';
import '../../state/asr_state.dart';
import '../../state/auth_state.dart';
import '../common/states.dart';
import '../navigation/app_routes.dart';
import '../settings/server_account_section.dart';
import '../settings/settings_widgets.dart';
import '../translation/translation_scope.dart';

/// 首次启动与手动重开的 5 步欢迎引导页：
/// 1. 登录与服务器选择（登录框为主体，服务器选择置于下方）；
/// 2. 外观与隐私；
/// 3. 播放与下载；
/// 4. AI 翻译；
/// 5. ASR 歌词（选填）。
class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key, this.firstRun = false, this.initialStep = 0});

  /// 为 true 时表示首次启动根页面：完成后通过 `pushReplacement` 进入 [AppShell]；
  /// 为 false 时表示从设置页重开：完成后直接 `pop` 返回设置页。
  final bool firstRun;

  /// 初始展示步骤（0..4），便于深链或测试直达某一步。
  final int initialStep;

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  static const List<String> _stepTitles = <String>[
    '登录',
    '外观与隐私',
    '播放与下载',
    'AI 翻译',
    'ASR 歌词',
  ];

  late int _step;
  late final PageController _pageController;
  final ServerAccountController _accountController = ServerAccountController();
  bool _finishing = false;

  @override
  void initState() {
    super.initState();
    _step = widget.initialStep.clamp(0, _stepTitles.length - 1);
    _pageController = PageController(initialPage: _step);
    _accountController.initFromAuth(context.read<AuthState>());
  }

  @override
  void dispose() {
    _pageController.dispose();
    _accountController.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    final target = step.clamp(0, _stepTitles.length - 1);
    if (target == _step) return;
    FocusScope.of(context).unfocus();
    setState(() => _step = target);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _previousStep() {
    if (_step <= 0) return;
    _goToStep(_step - 1);
  }

  Future<void> _nextFromStep(AuthState auth) async {
    if (_step == 0) {
      FocusScope.of(context).unfocus();
      final result = await _accountController.saveSelectedServer(auth);
      if (!mounted || !result.ok) return;
      if (result.serverChanged) {
        showSnack(context, '已切换到 ${auth.serverUrl}');
      }
      _goToStep(1);
      return;
    }
    if (_step < _stepTitles.length - 1) {
      _goToStep(_step + 1);
    }
  }

  Future<void> _login(AuthState auth) async {
    FocusScope.of(context).unfocus();
    final name = _accountController.nameController.text.trim();
    final ok = await _accountController.login(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已登录为 $name');
      _goToStep(1);
    }
  }

  Future<void> _continueAsGuest(AuthState auth) async {
    FocusScope.of(context).unfocus();
    final ok = await _accountController.continueAsGuest(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已使用游客账号登录');
      _goToStep(1);
    }
  }

  Future<void> _confirmLogout(AuthState auth) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: Text('确定要退出当前账号「${auth.user.name}」吗？'),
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

  Future<void> _skipOrClose(AuthState auth) async {
    if (_finishing) return;
    if (!widget.firstRun) {
      Navigator.of(context).maybePop(false);
      return;
    }
    setState(() => _finishing = true);
    FocusScope.of(context).unfocus();
    // 若用户在登录页填写了有效服务器，跳过时一并保存；自定义地址为空时不阻塞跳过。
    if (_accountController.validateUrl() == null) {
      await _accountController.saveSelectedServer(
        auth,
        allowEmptyCustomSkip: true,
      );
    }
    if (!mounted) return;
    await _completeAndExit();
  }

  Future<void> _finishOnboarding() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    FocusScope.of(context).unfocus();
    await _completeAndExit();
  }

  Future<void> _completeAndExit() async {
    final settings = context.read<AppSettings>();
    final translation = maybeTranslationController(context, listen: false);
    settings.welcomeCompleted = true;
    await settings.flush();
    if (translation != null) {
      await translation.flush();
    }
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (!widget.firstRun && navigator.canPop()) {
      navigator.pop(true);
      return;
    }
    if (navigator.canPop()) {
      navigator.pop(true);
      return;
    }
    navigator.pushReplacement<void, void>(AppRoutes.shell());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final auth = context.watch<AuthState>();
    final settings = context.watch<AppSettings>();
    final asr = context.watch<AsrState>();
    final translation = maybeTranslationController(context);

    return ListenableBuilder(
      listenable: _accountController,
      builder: (context, _) {
        final busy = auth.busy || _accountController.saving || _finishing;
        return PopScope(
          canPop: _step == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _previousStep();
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: AppSurfaces.pageGradient(scheme),
            ),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    _buildHeader(context, busy, auth),
                    Expanded(
                      child: PageView(
                        controller: _pageController,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          _buildLoginStep(context, auth, busy),
                          _buildAppearanceStep(context, settings),
                          _buildPlaybackDownloadStep(context, settings),
                          _buildTranslationStep(context, translation),
                          _buildAsrStep(context, asr),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              bottomNavigationBar: _buildBottomBar(context, auth, busy),
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // 顶部与底部导航栏
  // ---------------------------------------------------------------------------

  Widget _buildHeader(BuildContext context, bool busy, AuthState auth) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: _step > 0
                ? IconButton(
                    key: const ValueKey<String>('welcome-top-back'),
                    tooltip: '上一步',
                    onPressed: busy ? null : _previousStep,
                    icon: const Icon(Icons.arrow_back_rounded),
                  )
                : (!widget.firstRun
                      ? IconButton(
                          key: const ValueKey<String>('welcome-top-close'),
                          tooltip: '关闭',
                          onPressed: busy ? null : () => _skipOrClose(auth),
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _stepTitles.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        width: i == _step ? 22 : 10,
                        height: 5,
                        decoration: BoxDecoration(
                          borderRadius: AppRadius.radiusPill,
                          color: i == _step
                              ? scheme.primary
                              : (i < _step
                                    ? scheme.primary.withValues(alpha: 0.45)
                                    : scheme.outlineVariant.withValues(
                                        alpha: 0.5,
                                      )),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${_step + 1} / ${_stepTitles.length} · ${_stepTitles[_step]}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey<String>('welcome-skip'),
            onPressed: busy ? null : () => _skipOrClose(auth),
            child: Text(widget.firstRun ? '跳过' : '关闭'),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, AuthState auth, bool busy) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.92),
        border: Border(top: BorderSide(color: AppSurfaces.glassBorder(scheme))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              if (_step > 0) ...[
                OutlinedButton(
                  key: const ValueKey<String>('welcome-prev'),
                  onPressed: busy ? null : _previousStep,
                  child: const Text('上一步'),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: _step < _stepTitles.length - 1
                    ? FilledButton(
                        key: const ValueKey<String>('welcome-next'),
                        onPressed: busy ? null : () => _nextFromStep(auth),
                        child: const Text('下一步'),
                      )
                    : FilledButton(
                        key: const ValueKey<String>('welcome-finish'),
                        onPressed: busy ? null : _finishOnboarding,
                        child: Text(widget.firstRun ? '进入 Kikoe' : '完成'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 步骤 1：登录（主登录框占主体，服务器选择位于下方）
  // ---------------------------------------------------------------------------

  Widget _buildLoginStep(BuildContext context, AuthState auth, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView(
      key: const ValueKey<String>('welcome-step-0-list'),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              borderRadius: AppRadius.radiusLg,
              color: AppTheme.brandFill(scheme),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.35),
                width: 0.8,
              ),
            ),
            child: Icon(
              Icons.headphones_rounded,
              size: 30,
              color: AppTheme.onBrandFill(scheme),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            'Kikoe',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (auth.isAuthenticated)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AuthStatusBanner(
              auth: auth,
              onLogout: busy ? null : () => _confirmLogout(auth),
            ),
          ),
        Material(
          key: const ValueKey<String>('welcome-login-card'),
          color: AppSurfaces.card(scheme),
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.35),
              width: 0.8,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '登录账号',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _accountController.nameController,
                  enabled: !busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _accountController.passwordController,
                  enabled: !busy,
                  obscureText: _accountController.obscurePassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _login(auth),
                  decoration: InputDecoration(
                    labelText: '密码',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    suffixIcon: IconButton(
                      tooltip: _accountController.obscurePassword
                          ? '显示密码'
                          : '隐藏密码',
                      onPressed: _accountController.toggleObscurePassword,
                      icon: Icon(
                        _accountController.obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (_accountController.errorText != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: scheme.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _accountController.errorText!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey<String>('welcome-login-submit'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: busy ? null : () => _login(auth),
                  icon: _accountController.saving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded, size: 18),
                  label: Text(_accountController.saving ? '正在登录…' : '登录'),
                ),
                if (_accountController.isAsmrOne) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('welcome-login-guest'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                    ),
                    onPressed: busy ? null : () => _continueAsGuest(auth),
                    icon: const Icon(Icons.person_outline_rounded, size: 18),
                    label: const Text('游客登录'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        _buildServerSelectorCard(context, busy),
      ],
    );
  }

  Widget _buildServerSelectorCard(BuildContext context, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Theme(
      data: compactSettingsTheme(theme),
      child: SettingsSectionCard(
        key: const ValueKey<String>('welcome-server-card'),
        title: '服务器',
        icon: Icons.dns_outlined,
        topGap: 16,
        showDividers: false,
        children: [
          RadioGroup<ServerPreset>(
            groupValue: _accountController.preset,
            onChanged: (value) {
              if (busy || value == null) return;
              _accountController.selectPreset(value);
            },
            child: Column(
              children: [
                RadioListTile<ServerPreset>(
                  value: ServerPreset.asmrOne,
                  enabled: !busy,
                  secondary: const Icon(Icons.cloud_outlined),
                  title: const Text('ASMR One'),
                  subtitle: const Text(ServerAccountController.asmrOneUrl),
                ),
                const Divider(),
                RadioListTile<ServerPreset>(
                  value: ServerPreset.asmr200,
                  enabled: !busy,
                  secondary: const Icon(Icons.cloud_queue_outlined),
                  title: const Text('ASMR 200'),
                  subtitle: const Text(ServerAccountController.asmr200Url),
                ),
                const Divider(),
                RadioListTile<ServerPreset>(
                  value: ServerPreset.custom,
                  enabled: !busy,
                  secondary: const Icon(Icons.dns_outlined),
                  title: const Text('自定义服务器'),
                  subtitle: const Text('自建 Kikoeru 地址'),
                ),
              ],
            ),
          ),
          if (_accountController.preset == ServerPreset.custom)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: TextField(
                controller: _accountController.customUrlController,
                enabled: !busy,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: '服务器地址',
                  hintText: 'http://192.168.1.10:8888',
                  prefixIcon: Icon(Icons.link_rounded),
                  isDense: true,
                ),
                onChanged: (_) => _accountController.onCustomUrlChanged(),
                onSubmitted: (_) {
                  FocusScope.of(context).unfocus();
                  _accountController.testConnection();
                },
              ),
            ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _accountController.testing || busy
                      ? null
                      : () {
                          FocusScope.of(context).unfocus();
                          _accountController.testConnection();
                        },
                  icon: _accountController.testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_rounded, size: 18),
                  label: Text(_accountController.testing ? '正在测试…' : '测试连接'),
                ),
                if (_accountController.testMessage != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        _accountController.testOk
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                        size: 16,
                        color: _accountController.testOk
                            ? scheme.primary
                            : scheme.error,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _accountController.testMessage!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: _accountController.testOk
                                ? scheme.primary
                                : scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 步骤 2：外观与隐私
  // ---------------------------------------------------------------------------

  Widget _buildAppearanceStep(BuildContext context, AppSettings settings) {
    return _buildSettingPageBody(
      context,
      listKey: const ValueKey<String>('welcome-step-1-list'),
      heroIcon: Icons.palette_outlined,
      heroTitle: '外观与隐私',
      heroDescription: '定制应用深浅色外观与强调色，并配置敏感作品封面模糊及首页内容过滤规则。',
      children: [
        SettingsSectionCard(
          title: '主题风格',
          icon: Icons.contrast_rounded,
          children: [
            StackedSettingRow(
              icon: Icons.brightness_6_outlined,
              title: '主题模式',
              subtitle: '选择跟随系统深浅色切换，或始终使用浅色 / 深色界面',
              child: ThemeModeWrap(
                keyPrefix: 'welcome-theme-mode',
                selected: settings.themeMode,
                onChanged: (mode) => settings.themeMode = mode,
              ),
            ),
            StackedSettingRow(
              icon: Icons.color_lens_outlined,
              title: '主题色',
              subtitle: '挑选主要按钮、选态与导航高亮颜色，默认为 Kikoe 淡粉风格',
              child: ThemeColorWrap(
                keyPrefix: 'welcome-theme-color',
                seedColorValue: settings.seedColorValue,
                onChanged: (value) => settings.seedColorValue = value,
              ),
            ),
          ],
        ),
        SettingsSectionCard(
          title: '隐私与过滤',
          icon: Icons.shield_outlined,
          children: [
            SwitchListTile(
              key: const ValueKey<String>('welcome-blur-nsfw'),
              secondary: const Icon(Icons.visibility_off_outlined),
              title: const Text('模糊 NSFW 封面'),
              subtitle: const Text('浏览列表与作品详情时默认模糊遮挡敏感封面，点击封面可临时查看'),
              value: settings.blurNsfwCovers,
              onChanged: (value) => settings.blurNsfwCovers = value,
            ),
            SwitchListTile(
              key: const ValueKey<String>('welcome-hide-nsfw'),
              secondary: const Icon(Icons.filter_alt_outlined),
              title: const Text('首页隐藏 R18'),
              subtitle: const Text('在首页最新收录、热门与推荐信息流中自动过滤 R18 分级作品'),
              value: settings.hideNsfwInHome,
              onChanged: (value) => settings.hideNsfwInHome = value,
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 步骤 3：播放与下载
  // ---------------------------------------------------------------------------

  Widget _buildPlaybackDownloadStep(
    BuildContext context,
    AppSettings settings,
  ) {
    final quality = settings.preferLowQuality
        ? AudioQuality.compressed
        : AudioQuality.lossless;
    return _buildSettingPageBody(
      context,
      listKey: const ValueKey<String>('welcome-step-2-list'),
      heroIcon: Icons.play_circle_outline_rounded,
      heroTitle: '播放与下载',
      heroDescription: '设置在线试听的音频品质偏好、流量缓存策略以及离线下载的网络约束。',
      children: [
        SettingsSectionCard(
          title: '音质与缓存',
          icon: Icons.graphic_eq_rounded,
          children: [
            StackedSettingRow(
              icon: Icons.high_quality_outlined,
              title: '音质偏好',
              subtitle: '「原声」优先加载原始无损或高码率音轨；「压缩」优先加载体积更小的转码音频以节省流量',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in AudioQuality.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'welcome-audio-quality-${option.name}',
                      ),
                      label: Text(option.label),
                      selected: quality == option,
                      showCheckmark: false,
                      onSelected: (_) {
                        settings.preferLowQuality =
                            option == AudioQuality.compressed;
                      },
                    ),
                ],
              ),
            ),
            SwitchListTile(
              key: const ValueKey<String>('welcome-stream-cache'),
              secondary: const Icon(Icons.cached_rounded),
              title: const Text('边听边缓存'),
              subtitle: const Text('在线播放时同步保存音频到本地缓存，再次收听秒开且不重复耗流'),
              value: settings.enableStreamCache,
              onChanged: (value) => settings.enableStreamCache = value,
            ),
          ],
        ),
        SettingsSectionCard(
          title: '离线下载',
          icon: Icons.download_outlined,
          children: [
            SwitchListTile(
              key: const ValueKey<String>('welcome-wifi-only'),
              secondary: const Icon(Icons.wifi_rounded),
              title: const Text('仅 Wi-Fi 下载'),
              subtitle: const Text('使用移动数据时自动暂停新下载与队列任务，接入 Wi-Fi 后自动继续'),
              value: settings.wifiOnlyDownloads,
              onChanged: (value) => settings.wifiOnlyDownloads = value,
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 步骤 4：AI 翻译
  // ---------------------------------------------------------------------------

  Widget _buildTranslationStep(
    BuildContext context,
    TranslationController? controller,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (controller == null) {
      return _buildSettingPageBody(
        context,
        listKey: const ValueKey<String>('welcome-step-3-list'),
        heroIcon: Icons.translate_rounded,
        heroTitle: 'AI 翻译',
        heroDescription: '自动将作品标题、曲目名、台本文档与插画中的外文内容翻译为你的常用语言。',
        children: const [
          _FeatureTipBanner(
            icon: Icons.info_outline_rounded,
            text: '当前未加载翻译控制器，进入应用后可在「设置 → 翻译」中继续调整。',
          ),
        ],
      );
    }

    final uniformProvider = controller.uniformTextProvider;
    return _buildSettingPageBody(
      context,
      listKey: const ValueKey<String>('welcome-step-3-list'),
      heroIcon: Icons.translate_rounded,
      heroTitle: 'AI 翻译',
      heroDescription: '自动将作品标题、曲目名、台本文档与插画中的外文内容翻译为常用语言，支持随时切换原文对照。',
      children: [
        SettingsSectionCard(
          title: '翻译开关与语言',
          icon: Icons.g_translate_rounded,
          children: [
            SwitchListTile(
              key: const ValueKey<String>('welcome-translation-enabled'),
              secondary: Icon(
                controller.hasAvailableChannel
                    ? Icons.verified_rounded
                    : Icons.translate_rounded,
                color: controller.hasAvailableChannel
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              title: const Text('启用 AI 翻译'),
              subtitle: const Text('开启后在列表、作品详情、文档查看器及图集面板提供译文能力'),
              value: controller.enabled,
              onChanged: controller.setEnabled,
            ),
            if (controller.enabled)
              StackedSettingRow(
                icon: Icons.language_rounded,
                title: '目标语言',
                subtitle: '所有文本、文档、图片与 ASR 译文字幕将翻译为此语言',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final language in TranslationLanguage.values)
                      ChoiceChip(
                        key: ValueKey<String>(
                          'welcome-translation-lang-${language.code}',
                        ),
                        label: Text(language.label),
                        selected: controller.targetLanguage == language,
                        showCheckmark: false,
                        onSelected: (_) =>
                            controller.setTargetLanguage(language),
                      ),
                  ],
                ),
              ),
          ],
        ),
        if (controller.enabled)
          SettingsSectionCard(
            title: '翻译渠道与参数',
            icon: Icons.hub_outlined,
            children: [
              StackedSettingRow(
                icon: Icons.tune_rounded,
                title: '默认文本渠道',
                subtitle:
                    'Index 与 Bing 为免费免 Key 通道；LLM 可配置任意 OpenAI 兼容模型获得更自然的长句翻译',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final provider in const <TranslationProvider>[
                      TranslationProvider.bilibili,
                      TranslationProvider.bing,
                      TranslationProvider.deepseek,
                    ])
                      ChoiceChip(
                        key: ValueKey<String>(
                          'welcome-translation-provider-${provider.value}',
                        ),
                        label: Text(_translationProviderLabel(provider)),
                        selected: uniformProvider == provider,
                        showCheckmark: false,
                        onSelected: (_) =>
                            controller.setTextScenesProvider(provider),
                      ),
                  ],
                ),
              ),
              if (uniformProvider == TranslationProvider.bilibili)
                StackedSettingRow(
                  icon: Icons.memory_rounded,
                  title: 'Index 模型尺寸',
                  subtitle: '免费公开通道无需 API Key，支持文本与图片视觉翻译',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final size in BilibiliModelSize.values)
                        ChoiceChip(
                          key: ValueKey<String>(
                            'welcome-translation-index-${size.name}',
                          ),
                          label: Text(size.label),
                          selected: controller.bilibiliModel == size,
                          showCheckmark: false,
                          onSelected: (_) => controller.setBilibiliModel(size),
                        ),
                    ],
                  ),
                ),
              if (uniformProvider == TranslationProvider.bing)
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: _FeatureTipBanner(
                    icon: Icons.check_circle_outline_rounded,
                    text: 'Bing 免费通道无需配置即可翻译标题、曲目与台本；图片翻译场景仍默认使用 Index 视觉通道。',
                  ),
                ),
              if (uniformProvider == TranslationProvider.deepseek ||
                  uniformProvider == null) ...[
                ListTile(
                  key: const ValueKey<String>('welcome-llm-endpoint'),
                  leading: const Icon(Icons.link_rounded),
                  title: const Text('LLM Endpoint'),
                  subtitle: const Text('OpenAI Chat Completions 兼容接口地址'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 96),
                        child: Text(
                          settingsHostLabel(controller.baseUrl),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _editLlmEndpoint(context, controller),
                        style: settingsCompactTextButtonStyle,
                        child: const Text('编辑'),
                      ),
                    ],
                  ),
                ),
                _ApiKeyTile(
                  key: const ValueKey<String>('welcome-llm-key'),
                  title: 'LLM API Key',
                  subtitle: '普通文本输入框，可直接粘贴并仅保存在本机安全存储',
                  configured: controller.configured,
                  maskedValue: controller.maskedApiKey,
                  highlightMissing: true,
                  onEdit: () => _editLlmApiKey(context, controller),
                  onClear: () async {
                    await controller.clearApiKey();
                    if (!context.mounted) return;
                    showSnack(context, '已清除 API Key');
                  },
                ),
              ],
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 步骤 5：ASR 歌词（选填）
  // ---------------------------------------------------------------------------

  Widget _buildAsrStep(BuildContext context, AsrState asr) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasKey = asr.apiKey != null && asr.apiKey!.trim().isNotEmpty;
    return _buildSettingPageBody(
      context,
      listKey: const ValueKey<String>('welcome-step-4-list'),
      heroIcon: Icons.subtitles_outlined,
      heroTitle: 'ASR 歌词',
      heroDescription: '选填功能。绑定语音识别服务后，可在作品详情长按曲目或从播放页为无字幕音轨自动生成时间轴歌词。',
      children: [
        SettingsSectionCard(
          title: '语音识别服务（选填）',
          icon: Icons.cloud_outlined,
          children: [
            StackedSettingRow(
              icon: Icons.auto_awesome_outlined,
              title: '服务提供方',
              subtitle: asr.isDashscope
                  ? '推荐使用阿里云百炼文件转写，支持长音频拆分与公开直链提交'
                  : '支持标准 OpenAI 音频转写接口及自建本地 Whisper 服务',
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final provider in AsrProvider.values)
                    ChoiceChip(
                      key: ValueKey<String>(
                        'welcome-asr-provider-${provider.id}',
                      ),
                      label: Text(provider.label),
                      selected: asr.provider == provider,
                      showCheckmark: false,
                      onSelected: (_) => asr.setProvider(provider),
                    ),
                ],
              ),
            ),
            ListTile(
              key: const ValueKey<String>('welcome-asr-base-url'),
              leading: const Icon(Icons.link_rounded),
              title: const Text('服务地址'),
              subtitle: const Text('语音识别接口的基础请求 URL'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 100),
                    child: Text(
                      settingsHostLabel(asr.baseUrl),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _editAsrBaseUrl(context, asr),
                    style: settingsCompactTextButtonStyle,
                    child: const Text('编辑'),
                  ),
                ],
              ),
            ),
            _ApiKeyTile(
              key: const ValueKey<String>('welcome-asr-key'),
              title: '${asr.provider.label} API Key',
              subtitle: '暂不配置可留空，不影响其他功能使用',
              configured: hasKey,
              maskedValue: asr.maskedApiKey,
              highlightMissing: false,
              onEdit: () => _editAsrApiKey(context, asr),
              onClear: () async {
                await asr.clearAsrApiKey();
                if (!context.mounted) return;
                showSnack(context, '已清除 API Key');
              },
            ),
          ],
        ),
        SettingsSectionCard(
          title: '识别偏好',
          icon: Icons.language_rounded,
          children: [
            StackedSettingRow(
              icon: Icons.record_voice_over_outlined,
              title: '识别语言',
              subtitle: '明确指定音声主要语种可提升识别准确率，日系音声建议选择「日语」',
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final option in AsrLanguageOptions.all)
                    ChoiceChip(
                      key: ValueKey<String>('welcome-asr-lang-${option.code}'),
                      label: Text(option.label),
                      selected: asr.language == option.code,
                      showCheckmark: false,
                      onSelected: (_) => asr.setLanguage(option.code),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 公共设置页脚手架与弹窗编辑
  // ---------------------------------------------------------------------------

  Widget _buildSettingPageBody(
    BuildContext context, {
    required Key listKey,
    required IconData heroIcon,
    required String heroTitle,
    required String heroDescription,
    required List<Widget> children,
  }) {
    final baseTheme = Theme.of(context);
    final relaxedTheme = compactSettingsTheme(baseTheme);
    final relaxedTileTheme = relaxedTheme.listTileTheme.copyWith(
      minVerticalPadding: 8,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: settingsRowInset,
        vertical: 4,
      ),
    );
    return Theme(
      data: relaxedTheme.copyWith(listTileTheme: relaxedTileTheme),
      child: ListView(
        key: listKey,
        padding: const EdgeInsets.fromLTRB(
          AppRadius.pagePadding,
          8,
          AppRadius.pagePadding,
          28,
        ),
        children: [
          _StepHeroBanner(
            icon: heroIcon,
            title: heroTitle,
            description: heroDescription,
          ),
          ...children,
        ],
      ),
    );
  }

  static String _translationProviderLabel(TranslationProvider provider) =>
      switch (provider) {
        TranslationProvider.deepseek => 'LLM',
        TranslationProvider.bing => 'Bing 免费',
        TranslationProvider.bilibili => 'Index',
      };

  Future<void> _editLlmEndpoint(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await showLlmEndpointDialog(
      context,
      initial: controller.baseUrl,
    );
    if (value == null || !context.mounted) return;
    controller.setBaseUrl(value);
    showSnack(context, '已保存 LLM Endpoint');
  }

  Future<void> _editLlmApiKey(
    BuildContext context,
    TranslationController controller,
  ) async {
    final value = await showPlainTextInputDialog(
      context,
      title: 'LLM API Key',
      hint: 'sk-...',
      helper: '仅保存在本机安全存储，不会上传到服务器',
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      showSnack(context, 'API Key 不能为空', error: true);
      return;
    }
    await controller.setApiKey(value);
    if (!context.mounted) return;
    showSnack(context, 'API Key 已保存到安全存储');
  }

  Future<void> _editAsrBaseUrl(BuildContext context, AsrState asr) async {
    final isDashscope = asr.isDashscope;
    final value = await showPlainTextInputDialog(
      context,
      title: isDashscope ? '百炼服务地址' : 'ASR 服务地址',
      initial: asr.baseUrl,
      hint: isDashscope
          ? AsrProviderDefaults.dashscopeBaseUrl
          : 'https://api.openai.com/v1',
      keyboardType: TextInputType.url,
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      showSnack(context, '服务地址不能为空', error: true);
      return;
    }
    asr.setBaseUrl(value);
    showSnack(context, '已保存服务地址');
  }

  Future<void> _editAsrApiKey(BuildContext context, AsrState asr) async {
    final isDashscope = asr.isDashscope;
    final value = await showPlainTextInputDialog(
      context,
      title: isDashscope ? '百炼 API Key' : 'ASR API Key',
      hint: isDashscope ? 'sk-...（阿里云百炼控制台 API-KEY）' : 'sk-...',
      helper: '仅保存在本机安全存储，不会上传到服务器',
    );
    if (value == null || !context.mounted) return;
    if (value.isEmpty) {
      showSnack(context, 'API Key 不能为空', error: true);
      return;
    }
    await asr.setAsrApiKey(value);
    if (!context.mounted) return;
    showSnack(context, 'API Key 已保存到安全存储');
  }
}

class _StepHeroBanner extends StatelessWidget {
  const _StepHeroBanner({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.3),
          width: 0.8,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.brandFill(scheme),
              borderRadius: AppRadius.radiusMd,
            ),
            child: Icon(icon, size: 24, color: AppTheme.onBrandFill(scheme)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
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

class _FeatureTipBanner extends StatelessWidget {
  const _FeatureTipBanner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: AppRadius.radiusMd,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ApiKeyTile extends StatelessWidget {
  const _ApiKeyTile({
    super.key,
    required this.title,
    this.subtitle,
    required this.configured,
    required this.maskedValue,
    required this.highlightMissing,
    required this.onEdit,
    required this.onClear,
  });

  final String title;
  final String? subtitle;
  final bool configured;
  final String maskedValue;
  final bool highlightMissing;
  final VoidCallback onEdit;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusColor = !configured && highlightMissing
        ? scheme.error
        : scheme.onSurfaceVariant;
    return ListTile(
      leading: const Icon(Icons.key_rounded),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 86),
            child: Text(
              configured ? maskedValue : '未设置',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                color: statusColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: onEdit,
            style: settingsCompactTextButtonStyle,
            child: const Text('设置'),
          ),
          if (configured)
            IconButton(
              tooltip: '清除 API Key',
              visualDensity: VisualDensity.compact,
              onPressed: onClear,
              icon: const Icon(Icons.delete_outline_rounded, size: 18),
            ),
        ],
      ),
    );
  }
}
