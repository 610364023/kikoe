import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../state/auth_state.dart';
import '../common/states.dart';
import 'server_account_section.dart';

/// 设置中的账号登录与服务器配置页（沿用欢迎页登录界面）。
class AccountLoginPage extends StatefulWidget {
  const AccountLoginPage({super.key});

  @override
  State<AccountLoginPage> createState() => _AccountLoginPageState();
}

class _AccountLoginPageState extends State<AccountLoginPage> {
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

  Future<void> _login(AuthState auth) async {
    FocusScope.of(context).unfocus();
    final name = _controller.nameController.text.trim();
    final ok = await _controller.login(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已登录为 $name');
      Navigator.of(context).maybePop(true);
    }
  }

  Future<void> _continueAsGuest(AuthState auth) async {
    FocusScope.of(context).unfocus();
    final ok = await _controller.continueAsGuest(auth);
    if (!mounted) return;
    if (ok) {
      showSnack(context, '已使用游客账号登录');
      Navigator.of(context).maybePop(true);
    }
  }

  Future<void> _saveServer(AuthState auth) async {
    FocusScope.of(context).unfocus();
    final result = await _controller.saveSelectedServer(auth);
    if (!mounted || !result.ok) return;
    if (result.serverChanged) {
      showSnack(context, '已切换到 ${auth.serverUrl}');
    }
    Navigator.of(context).maybePop(true);
  }

  Future<void> _confirmLogout(AuthState auth) async {
    final loggedOut = await confirmLogoutDialog(context, auth);
    if (!loggedOut || !mounted) return;
    showSnack(context, '已退出登录');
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
          appBar: glassAppBar(context, title: const Text('服务器与账号')),
          body: Container(
            decoration: BoxDecoration(
              gradient: AppSurfaces.pageGradient(scheme),
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                AppRadius.pagePadding,
                glassAppBarInset(context) + 12,
                AppRadius.pagePadding,
                28,
              ),
              children: [
                if (auth.isLoggedIn)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: AuthStatusBanner(
                      auth: auth,
                      onLogout: busy ? null : () => _confirmLogout(auth),
                    ),
                  ),
                LoginFormCard(
                  key: const ValueKey<String>('account-login-card'),
                  controller: _controller,
                  busy: busy,
                  submitKey: const ValueKey<String>('account-login-submit'),
                  guestKey: const ValueKey<String>('account-login-guest'),
                  onLogin: () => _login(auth),
                  onGuest: () => _continueAsGuest(auth),
                ),
                ServerSelectorCard(
                  key: const ValueKey<String>('account-server-card'),
                  controller: _controller,
                  busy: busy,
                  saveServerKey: const ValueKey<String>('account-server-save'),
                  onSaveServer: () => _saveServer(auth),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
