import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/auth.dart';
import '../../state/auth_state.dart';
import 'settings_widgets.dart';

/// 服务器预设。
enum ServerPreset { asmrOne, asmr200, custom }

/// 服务器与账号表单状态控制器：被 `ServerSetupPage` 与 `WelcomePage` 共享，
/// 统一地址归一化、连通性探测、账号登录与游客登录流程。
class ServerAccountController extends ChangeNotifier {
  static const String asmrOneUrl = ApiDefaults.defaultBaseUrl;
  static const String asmr200Url = 'https://api.asmr-200.com';

  final TextEditingController customUrlController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  ServerPreset _preset = ServerPreset.asmrOne;
  bool _obscurePassword = true;
  bool _testing = false;
  bool _saving = false;
  bool _testOk = false;
  String? _testMessage;
  String? _errorText;
  bool _disposed = false;

  ServerPreset get preset => _preset;
  bool get obscurePassword => _obscurePassword;
  bool get testing => _testing;
  bool get saving => _saving;
  bool get testOk => _testOk;
  String? get testMessage => _testMessage;
  String? get errorText => _errorText;
  bool get isAsmrOne {
    if (_preset == ServerPreset.custom &&
        customUrlController.text.trim().isEmpty) {
      return false;
    }
    return ServerKind.detect(url) == ServerKind.asmrOne;
  }

  String get url {
    switch (_preset) {
      case ServerPreset.asmrOne:
        return asmrOneUrl;
      case ServerPreset.asmr200:
        return asmr200Url;
      case ServerPreset.custom:
        return normalizeCustomUrl(customUrlController.text);
    }
  }

  /// 按当前 [AuthState] 初始化默认选项与用户名。
  void initFromAuth(AuthState auth) {
    final current = auth.serverUrl;
    if (current == asmr200Url) {
      _preset = ServerPreset.asmr200;
    } else if (current == asmrOneUrl) {
      _preset = ServerPreset.asmrOne;
    } else if (current.isNotEmpty) {
      _preset = ServerPreset.custom;
      customUrlController.text = current;
    }
    if (auth.isLoggedIn) {
      nameController.text = auth.user.name;
    }
  }

  /// 自定义地址归一化：没写协议时，局域网 / localhost 默认 http，其它默认 https。
  static String normalizeCustomUrl(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return asmrOneUrl;
    if (text.contains('://')) return KikoeruApi.normalizeBaseUrl(text);
    final lower = text.toLowerCase();
    final isLocal =
        lower.startsWith('localhost') ||
        lower.startsWith('127.') ||
        lower.startsWith('192.168.') ||
        lower.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(lower);
    return KikoeruApi.normalizeBaseUrl('${isLocal ? 'http' : 'https'}://$text');
  }

  String? validateUrl() {
    if (_preset == ServerPreset.custom &&
        customUrlController.text.trim().isEmpty) {
      return '请输入服务器地址';
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '地址格式不正确，请填写 http:// 或 https:// 开头的地址';
    }
    return null;
  }

  void selectPreset(ServerPreset preset) {
    if (_preset == preset && _errorText == null && _testMessage == null) return;
    _preset = preset;
    _errorText = null;
    _testMessage = null;
    _notify();
  }

  void onCustomUrlChanged() {
    if (_testMessage == null && _errorText == null) return;
    _testMessage = null;
    _errorText = null;
    _notify();
  }

  void toggleObscurePassword() {
    _obscurePassword = !_obscurePassword;
    _notify();
  }

  Future<void> testConnection() async {
    if (_testing) return;
    final urlError = validateUrl();
    if (urlError != null) {
      _errorText = urlError;
      _notify();
      return;
    }
    _testing = true;
    _testMessage = null;
    _errorText = null;
    _notify();
    final api = KikoeruApi(baseUrl: url);
    final stopwatch = Stopwatch()..start();
    var ok = false;
    try {
      ok = await api.healthCheck();
    } catch (_) {}
    stopwatch.stop();
    api.dispose();
    if (_disposed) return;
    _testing = false;
    _testOk = ok;
    _testMessage = ok
        ? '连接成功 · 耗时 ${stopwatch.elapsedMilliseconds} ms'
        : '无法连接该服务器，请检查地址与网络';
    _notify();
  }

  Future<bool> login(AuthState auth) async {
    final urlError = validateUrl();
    if (urlError != null) {
      _errorText = urlError;
      _notify();
      return false;
    }
    final name = nameController.text.trim();
    final password = passwordController.text;
    if (name.isEmpty || password.isEmpty) {
      _errorText = '请输入用户名和密码';
      _notify();
      return false;
    }
    if (auth.busy || _saving) return false;
    _saving = true;
    _errorText = null;
    _notify();
    final ok = await auth.changeServer(url, name: name, password: password);
    if (_disposed) return ok;
    _saving = false;
    if (!ok) {
      _errorText = auth.error ?? '登录失败，请检查用户名和密码';
      auth.clearError();
    }
    _notify();
    return ok;
  }

  Future<bool> continueAsGuest(AuthState auth) async {
    if (auth.busy || _saving) return false;
    final urlError = validateUrl();
    if (urlError != null) {
      _errorText = urlError;
      _notify();
      return false;
    }
    _saving = true;
    _errorText = null;
    _notify();
    if (url != auth.serverUrl) {
      await auth.changeServer(url);
      if (_disposed) return false;
    }
    final ok = await auth.continueAsGuest();
    if (_disposed) return ok;
    _saving = false;
    if (!ok) {
      _errorText = auth.error ?? '游客登录失败，请稍后重试';
      auth.clearError();
    }
    _notify();
    return ok;
  }

  /// 保存所选服务器地址（不登录）。返回当前是否切换了服务器，以及是否校验通过。
  Future<({bool ok, bool serverChanged})> saveSelectedServer(
    AuthState auth, {
    bool allowEmptyCustomSkip = false,
  }) async {
    if (auth.busy || _saving) return (ok: false, serverChanged: false);
    if (allowEmptyCustomSkip &&
        _preset == ServerPreset.custom &&
        customUrlController.text.trim().isEmpty) {
      return (ok: true, serverChanged: false);
    }
    final urlError = validateUrl();
    if (urlError != null) {
      _errorText = urlError;
      _notify();
      return (ok: false, serverChanged: false);
    }
    if (url == auth.serverUrl) {
      return (ok: true, serverChanged: false);
    }
    _saving = true;
    _errorText = null;
    _notify();
    final ok = await auth.changeServer(url);
    if (_disposed) return (ok: ok, serverChanged: ok);
    _saving = false;
    if (!ok) {
      _errorText = auth.error ?? '无法切换服务器';
      auth.clearError();
    }
    _notify();
    return (ok: ok, serverChanged: ok);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    customUrlController.dispose();
    nameController.dispose();
    passwordController.dispose();
    super.dispose();
  }
}

/// 当前服务器 / 账号状态横幅。
class AuthStatusBanner extends StatelessWidget {
  const AuthStatusBanner({super.key, required this.auth, this.onLogout});

  final AuthState auth;
  final VoidCallback? onLogout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (title, subtitle, icon) = switch (auth.status) {
      AuthStatus.initializing => (
        '正在连接服务器…',
        '请稍候，正在校验登录状态',
        Icons.sync_rounded,
      ),
      AuthStatus.authenticated => (
        '已登录：${auth.user.name}',
        '评分、收藏与账号歌单同步可用',
        Icons.verified_user_outlined,
      ),
      AuthStatus.guest => (
        '游客登录中',
        '共享游客账号，仅建议临时使用',
        Icons.person_outline_rounded,
      ),
      AuthStatus.unauthenticated => (
        '未登录 · 匿名浏览',
        '可浏览与播放，登录后可使用账号功能',
        Icons.public_rounded,
      ),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: AppRadius.radiusLg,
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.35),
          width: 0.8,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, color: scheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Text(
                  auth.serverUrl,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onLogout != null && auth.isAuthenticated)
            TextButton(
              onPressed: onLogout,
              child: Text('退出', style: TextStyle(color: scheme.error)),
            ),
        ],
      ),
    );
  }
}

/// 服务器选择分区卡片（ASMR One / ASMR 200 / 自定义 + 连接测试）。
class ServerSelectionCard extends StatelessWidget {
  const ServerSelectionCard({
    super.key,
    required this.controller,
    required this.busy,
    this.subtitle,
  });

  final ServerAccountController controller;
  final bool busy;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SettingsSectionCard(
      title: '选择服务器',
      icon: Icons.dns_outlined,
      subtitle: subtitle,
      children: [
        RadioListTile<ServerPreset>(
          value: ServerPreset.asmrOne,
          groupValue: controller.preset,
          onChanged: busy ? null : (value) => controller.selectPreset(value!),
          secondary: const Icon(Icons.cloud_outlined),
          title: const Text('ASMR One'),
          subtitle: const Text(
            '${ServerAccountController.asmrOneUrl} · 官方主站，内容最全',
          ),
        ),
        RadioListTile<ServerPreset>(
          value: ServerPreset.asmr200,
          groupValue: controller.preset,
          onChanged: busy ? null : (value) => controller.selectPreset(value!),
          secondary: const Icon(Icons.cloud_queue_outlined),
          title: const Text('ASMR 200'),
          subtitle: const Text(
            '${ServerAccountController.asmr200Url} · 官方前端默认镜像',
          ),
        ),
        RadioListTile<ServerPreset>(
          value: ServerPreset.custom,
          groupValue: controller.preset,
          onChanged: busy ? null : (value) => controller.selectPreset(value!),
          secondary: const Icon(Icons.dns_outlined),
          title: const Text('自定义服务器'),
          subtitle: const Text('支持自建 Kikoeru，例如 http://192.168.1.10:8888'),
        ),
        if (controller.preset == ServerPreset.custom)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: controller.customUrlController,
              enabled: !busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '服务器地址',
                hintText: 'http://192.168.1.10:8888',
                helperText: '会自动补全协议（局域网默认 http）并去掉 /api 后缀',
                prefixIcon: Icon(Icons.link_rounded),
                isDense: true,
              ),
              onChanged: (_) => controller.onCustomUrlChanged(),
              onSubmitted: (_) {
                FocusScope.of(context).unfocus();
                controller.testConnection();
              },
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: controller.testing || busy
                  ? null
                  : () {
                      FocusScope.of(context).unfocus();
                      controller.testConnection();
                    },
              icon: controller.testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering_rounded, size: 18),
              label: Text(controller.testing ? '正在测试…' : '测试连接'),
            ),
          ),
        ),
        if (controller.testMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  controller.testOk
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 18,
                  color: controller.testOk ? scheme.primary : scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.testMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: controller.testOk ? scheme.primary : scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Text(
            controller.isAsmrOne
                ? '当前服务器：ASMR One 兼容服务器'
                : '当前服务器：自建 Kikoeru 服务器',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// 账号登录分区卡片（用户名/密码登录 + ASMR One 游客登录 + 可选免登录按钮）。
class AccountLoginCard extends StatelessWidget {
  const AccountLoginCard({
    super.key,
    required this.controller,
    required this.busy,
    required this.onLogin,
    required this.onGuest,
    this.onAnonymous,
    this.anonymousLabel = '免登录浏览',
    this.subtitle = '登录不是必填项，匿名即可浏览与播放',
  });

  final ServerAccountController controller;
  final bool busy;
  final VoidCallback onLogin;
  final VoidCallback onGuest;
  final VoidCallback? onAnonymous;
  final String anonymousLabel;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SettingsSectionCard(
      title: '登录账号',
      icon: Icons.manage_accounts_outlined,
      subtitle: subtitle,
      showDividers: false,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: TextField(
            controller: controller.nameController,
            enabled: !busy,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '用户名',
              prefixIcon: Icon(Icons.person_outline_rounded),
              isDense: true,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: controller.passwordController,
            enabled: !busy,
            obscureText: controller.obscurePassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => onLogin(),
            decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              isDense: true,
              suffixIcon: IconButton(
                tooltip: controller.obscurePassword ? '显示密码' : '隐藏密码',
                onPressed: controller.toggleObscurePassword,
                icon: Icon(
                  controller.obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ),
        if (controller.errorText != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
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
                    controller.errorText!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : onLogin,
              icon: controller.saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login_rounded, size: 18),
              label: Text(controller.saving ? '正在登录…' : '登录'),
            ),
          ),
        ),
        if (controller.isAsmrOne)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: busy ? null : onGuest,
                icon: const Icon(Icons.person_outline_rounded, size: 18),
                label: const Text('游客登录'),
              ),
            ),
          ),
        if (onAnonymous != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: busy ? null : onAnonymous,
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: Text(anonymousLabel),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Text(
            '无需登录即可浏览、搜索与播放；登录后可使用评分、收藏、'
            '歌单与进度同步。游客账号为 ASMR One 公共共享账号，仅供临时体验。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}
