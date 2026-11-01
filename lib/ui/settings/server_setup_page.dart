import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass.dart';
import '../../data/api/kikoeru_api.dart';
import '../../data/models/auth.dart';
import '../../state/auth_state.dart';
import '../common/states.dart';
import '../shell/app_shell.dart';

/// 服务器预设。
enum _ServerPreset { asmrOne, asmr200, custom }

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
  static const String _asmrOneUrl = ApiDefaults.defaultBaseUrl;
  static const String _asmr200Url = 'https://api.asmr-200.com';

  late final TextEditingController _customUrlController;
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  _ServerPreset _preset = _ServerPreset.asmrOne;
  bool _obscurePassword = true;
  bool _testing = false;
  bool _saving = false;
  bool _testOk = false;
  String? _testMessage;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _customUrlController = TextEditingController();
    final auth = context.read<AuthState>();
    final current = auth.serverUrl;
    if (current == _asmr200Url) {
      _preset = _ServerPreset.asmr200;
    } else if (current == _asmrOneUrl) {
      _preset = _ServerPreset.asmrOne;
    } else if (current.isNotEmpty) {
      // 兼容其它 ASMR One 镜像或自建服务器：作为自定义地址填入。
      _preset = _ServerPreset.custom;
      _customUrlController.text = current;
    }
    if (auth.isLoggedIn) _nameController.text = auth.user.name;
  }

  @override
  void dispose() {
    _customUrlController.dispose();
    _nameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // 地址工具
  // ---------------------------------------------------------------------------

  String get _url {
    switch (_preset) {
      case _ServerPreset.asmrOne:
        return _asmrOneUrl;
      case _ServerPreset.asmr200:
        return _asmr200Url;
      case _ServerPreset.custom:
        return _normalizeCustomUrl(_customUrlController.text);
    }
  }

  /// 自定义地址归一化：没写协议时，局域网 / localhost 默认 http，其它默认 https。
  String _normalizeCustomUrl(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return _asmrOneUrl;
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

  bool get _isAsmrOne => ServerKind.detect(_url) == ServerKind.asmrOne;

  String? _validateUrl() {
    if (_preset == _ServerPreset.custom &&
        _customUrlController.text.trim().isEmpty) {
      return '请输入服务器地址';
    }
    final uri = Uri.tryParse(_url);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '地址格式不正确，请填写 http:// 或 https:// 开头的地址';
    }
    return null;
  }

  void _selectPreset(_ServerPreset preset) {
    setState(() {
      _preset = preset;
      _errorText = null;
      _testMessage = null;
    });
  }

  // ---------------------------------------------------------------------------
  // 操作
  // ---------------------------------------------------------------------------

  Future<void> _testConnection() async {
    if (_testing) return;
    final urlError = _validateUrl();
    if (urlError != null) {
      setState(() => _errorText = urlError);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _testing = true;
      _testMessage = null;
      _errorText = null;
    });
    final api = KikoeruApi(baseUrl: _url);
    final stopwatch = Stopwatch()..start();
    var ok = false;
    try {
      ok = await api.healthCheck();
    } catch (_) {}
    stopwatch.stop();
    api.dispose();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = ok;
      _testMessage = ok
          ? '连接成功 · 耗时 ${stopwatch.elapsedMilliseconds} ms'
          : '无法连接该服务器，请检查地址与网络';
    });
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    final urlError = _validateUrl();
    if (urlError != null) {
      setState(() => _errorText = urlError);
      return;
    }
    final name = _nameController.text.trim();
    final password = _passwordController.text;
    if (name.isEmpty || password.isEmpty) {
      setState(() => _errorText = '请输入用户名和密码');
      return;
    }
    final auth = context.read<AuthState>();
    if (auth.busy || _saving) return;
    setState(() {
      _saving = true;
      _errorText = null;
    });
    final ok = await auth.changeServer(_url, name: name, password: password);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showSnack(context, '已登录为 $name');
      _finish();
    } else {
      setState(() => _errorText = auth.error ?? '登录失败，请检查用户名和密码');
      auth.clearError();
    }
  }

  Future<void> _continueAsGuest() async {
    final auth = context.read<AuthState>();
    if (auth.busy || _saving) return;
    final urlError = _validateUrl();
    if (urlError != null) {
      setState(() => _errorText = urlError);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _errorText = null;
    });
    if (_url != auth.serverUrl) {
      await auth.changeServer(_url);
      if (!mounted) return;
    }
    final ok = await auth.continueAsGuest();
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showSnack(context, '已使用游客账号登录（仅供临时使用）');
      _finish();
    } else {
      setState(() => _errorText = auth.error ?? '游客登录失败，请稍后重试');
      auth.clearError();
    }
  }

  /// 免登录浏览：只保存服务器地址，不登录。
  Future<void> _continueAnonymously() async {
    final auth = context.read<AuthState>();
    if (auth.busy || _saving) return;
    final urlError = _validateUrl();
    if (urlError != null) {
      setState(() => _errorText = urlError);
      return;
    }
    FocusScope.of(context).unfocus();
    if (_url != auth.serverUrl) {
      setState(() => _saving = true);
      final ok = await auth.changeServer(_url);
      if (!mounted) return;
      setState(() => _saving = false);
      if (!ok) {
        setState(() => _errorText = auth.error ?? '无法切换服务器');
        return;
      }
      showSnack(context, '已切换到 ${auth.serverUrl}');
    }
    _finish();
  }

  /// 关闭本页；若本页是根路由（首次启动引导），则替换为主框架。
  void _finish() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop(true);
      return;
    }
    navigator.pushReplacement<void, void>(
      MaterialPageRoute<void>(builder: (_) => const AppShell()),
    );
  }

  // ---------------------------------------------------------------------------
  // 构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final busy = auth.busy || _saving;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: glassAppBar(
        context,
        title: Text(widget.firstRun ? '欢迎使用 Kikoe' : '服务器与账号'),
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppSurfaces.pageGradient(scheme)),
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  0,
                  glassAppBarInset(context) + 8,
                  0,
                  24,
                ),
                children: [
                  if (widget.firstRun)
                    _buildWelcome(context)
                  else
                    _buildStatusBanner(context, auth),
                  _buildServerSection(context, busy),
                  _buildAccountSection(context, busy),
                ],
              ),
            ),
            if (widget.firstRun) _buildBottomBar(busy),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcome(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  colors: [AppTheme.seed, Color(0xFFB8438C)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.seed.withValues(alpha: 0.35),
                    blurRadius: 26,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: const Icon(
                Icons.headphones_rounded,
                size: 46,
                color: Colors.white,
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

  Widget _buildStatusBanner(BuildContext context, AuthState auth) {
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
        '评分、收藏等账号功能可用',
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: scheme.primaryContainer.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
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
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
          ],
        ),
      ),
    );
  }

  Widget _buildServerSection(BuildContext context, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _SetupSection(
      title: '选择服务器',
      subtitle: widget.firstRun
          ? '默认使用 ASMR One，也可以填写自建 Kikoeru 地址'
          : '切换服务器会清除当前登录凭据',
      children: [
        RadioListTile<_ServerPreset>(
          value: _ServerPreset.asmrOne,
          groupValue: _preset,
          onChanged: busy ? null : (value) => _selectPreset(value!),
          secondary: const Icon(Icons.cloud_outlined),
          title: const Text('ASMR One'),
          subtitle: const Text('$_asmrOneUrl · 官方主站，内容最全'),
        ),
        RadioListTile<_ServerPreset>(
          value: _ServerPreset.asmr200,
          groupValue: _preset,
          onChanged: busy ? null : (value) => _selectPreset(value!),
          secondary: const Icon(Icons.cloud_queue_outlined),
          title: const Text('ASMR 200'),
          subtitle: const Text('$_asmr200Url · 官方前端默认镜像'),
        ),
        RadioListTile<_ServerPreset>(
          value: _ServerPreset.custom,
          groupValue: _preset,
          onChanged: busy ? null : (value) => _selectPreset(value!),
          secondary: const Icon(Icons.dns_outlined),
          title: const Text('自定义服务器'),
          subtitle: const Text('支持自建 Kikoeru，例如 http://192.168.1.10:8888'),
        ),
        if (_preset == _ServerPreset.custom)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: TextField(
              controller: _customUrlController,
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
              onChanged: (_) => setState(() {
                _testMessage = null;
                _errorText = null;
              }),
              onSubmitted: (_) => _testConnection(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _testing || busy ? null : _testConnection,
              icon: _testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.wifi_tethering_rounded, size: 18),
              label: Text(_testing ? '正在测试…' : '测试连接'),
            ),
          ),
        ),
        if (_testMessage != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  _testOk
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 18,
                  color: _testOk ? scheme.primary : scheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _testMessage!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _testOk ? scheme.primary : scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text(
            _isAsmrOne ? '当前服务器：ASMR One 兼容服务器' : '当前服务器：自建 Kikoeru 服务器',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountSection(BuildContext context, bool busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return _SetupSection(
      title: '登录账号',
      subtitle: '登录不是必填项，匿名即可浏览与播放',
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: TextField(
            controller: _nameController,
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
            controller: _passwordController,
            enabled: !busy,
            obscureText: _obscurePassword,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _login(),
            decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              isDense: true,
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
        ),
        if (_errorText != null) _buildErrorText(context),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: busy ? null : _login,
              icon: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login_rounded, size: 18),
              label: Text(_saving ? '正在登录…' : '登录'),
            ),
          ),
        ),
        if (_isAsmrOne)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: busy ? null : _continueAsGuest,
                icon: const Icon(Icons.person_outline_rounded, size: 18),
                label: const Text('游客登录'),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: busy ? null : _continueAnonymously,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: Text(widget.firstRun ? '免登录开始使用' : '免登录浏览'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
          child: Text(
            '无需登录即可浏览、搜索与播放；登录后可使用评分、收藏、'
            '播放列表与进度等账号功能。游客账号是 ASMR One 的公共共享账号，'
            '数据与他人混用，仅供临时体验。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorText(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: scheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorText!,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.error),
            ),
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

/// 设置分区：标题 + 圆角卡片。
class _SetupSection extends StatelessWidget {
  const _SetupSection({
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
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
              borderRadius: BorderRadius.circular(12),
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
