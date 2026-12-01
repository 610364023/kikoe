import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../common/states.dart';
import '../shell/app_shell.dart';
import 'server_account_section.dart';

/// 服务器 / 账号设置页。
///
/// 支持 ASMR One、ASMR 200 镜像与自定义（自建 Kikoeru）服务器；
/// 可测试连通性、使用账号登录、ASMR One 游客登录或直接免登录浏览。
/// [firstRun] 为 true 时作为首次启动的欢迎引导页展示。
class ServerSetupPage extends StatefulWidget {
  const ServerSetupPage({super.key, this.firstRun = false});

  final bool firstRun;

  @override
  State<ServerSetupPage> createState() => _ServerSetupPageState();
}

class _ServerSetupPageState extends State<ServerSetupPage> {
  final ServerAccountController _controller = ServerAccountController();

  @override
  void initState() {
    super.initState();
    _controller.initFromAuth(context.read<AuthState>());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthState>();
    final name = _controller.nameController.text.trim();
    final ok = await _controller.login(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已登录为 $name');
      _finish();
    }
  }

  Future<void> _continueAsGuest() async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthState>();
    final ok = await _controller.continueAsGuest(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已使用游客账号登录（仅供临时使用）');
      _finish();
    }
  }

  /// 免登录浏览：只保存服务器地址，不登录。
  Future<void> _continueAnonymously() async {
    FocusScope.of(context).unfocus();
    final auth = context.read<AuthState>();
    final result = await _controller.saveSelectedServer(auth);
    if (!mounted || !result.ok) return;
    if (result.serverChanged) {
      showSnack(context, '已切换到 ${auth.serverUrl}');
    }
    _finish();
  }

  /// 关闭本页；若本页是根路由（首次启动引导），则替换为主框架。
  void _finish() {
    if (widget.firstRun) {
      context.read<AppSettings>().welcomeCompleted = true;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(true);
      return;
    }
    navigator.pushReplacement<void, void>(
      MaterialPageRoute<void>(builder: (_) => const AppShell()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final busy = auth.busy || _controller.saving;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: glassAppBar(
            context,
            title: Text(widget.firstRun ? '欢迎使用 Kikoe' : '服务器与账号'),
          ),
          body: Container(
            decoration: BoxDecoration(
              gradient: AppSurfaces.pageGradient(scheme),
            ),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      AppRadius.pagePadding,
                      glassAppBarInset(context) + 8,
                      AppRadius.pagePadding,
                      24,
                    ),
                    children: [
                      if (widget.firstRun)
                        _buildWelcome(context)
                      else
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 4),
                          child: AuthStatusBanner(auth: auth),
                        ),
                      ServerSelectionCard(
                        controller: _controller,
                        busy: busy,
                        subtitle: widget.firstRun
                            ? '默认使用 ASMR One，也可以填写自建 Kikoeru 地址'
                            : '切换服务器会清除当前登录凭据',
                      ),
                      AccountLoginCard(
                        controller: _controller,
                        busy: busy,
                        onLogin: _login,
                        onGuest: _continueAsGuest,
                        onAnonymous: _continueAnonymously,
                        anonymousLabel: widget.firstRun ? '免登录开始使用' : '免登录浏览',
                      ),
                    ],
                  ),
                ),
                if (widget.firstRun) _buildBottomBar(busy),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                borderRadius: AppRadius.radiusXl,
                color: AppTheme.brandFill(scheme),
              ),
              child: Icon(
                Icons.headphones_rounded,
                size: 46,
                color: AppTheme.onBrandFill(scheme),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              '欢迎使用 Kikoe',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              'Kikoeru / ASMR One 移动客户端',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 22),
          const _WelcomeFeature(
            icon: Icons.explore_outlined,
            title: '浏览与搜索',
            subtitle: '无需登录即可浏览、搜索与在线播放',
          ),
          const _WelcomeFeature(
            icon: Icons.subtitles_outlined,
            title: '同步歌词字幕',
            subtitle: '自动匹配 VTT / LRC 字幕，支持 ASR 生成',
          ),
          const _WelcomeFeature(
            icon: Icons.download_outlined,
            title: '离线下载',
            subtitle: '把喜欢的作品下载到本地，随时随地收听',
          ),
          const _WelcomeFeature(
            icon: Icons.lock_outline_rounded,
            title: '隐私优先',
            subtitle: '账号凭据保存在系统安全存储，不会离开本机',
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar(bool busy) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: busy ? null : _continueAnonymously,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            child: const Text('进入 Kikoe'),
          ),
        ),
      ),
    );
  }
}

/// 欢迎页功能点。
class _WelcomeFeature extends StatelessWidget {
  const _WelcomeFeature({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.6),
              borderRadius: AppRadius.radiusMd,
            ),
            child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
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
