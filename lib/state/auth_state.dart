import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/constants.dart';
import '../core/storage/secure_store.dart';
import '../data/api/api_exception.dart';
import '../data/api/kikoeru_api.dart';
import '../data/models/auth.dart';
import 'app_settings.dart';

/// 服务器 / 账号状态。
class AuthState extends ChangeNotifier {
  AuthState({required KikoeruApi api, required AppSettings settings})
    : _api = api,
      _settings = settings {
    _api.onUnauthorized = _handleUnauthorized;
  }

  final KikoeruApi _api;
  final AppSettings _settings;

  AuthStatus _status = AuthStatus.initializing;
  AuthSession? _session;
  String _serverUrl = ApiDefaults.defaultBaseUrl;
  bool _busy = false;
  String? _error;

  AuthStatus get status => _status;
  AuthSession? get session => _session;
  AuthUser get user => _session?.user ?? AuthUser.anonymous;
  bool get isLoggedIn =>
      _session != null && _session!.user.loggedIn && !_session!.user.isGuest;
  bool get isGuest => _session?.user.isGuest ?? false;
  bool get isAuthenticated =>
      _status == AuthStatus.authenticated || _status == AuthStatus.guest;
  String get serverUrl => _serverUrl;
  ServerKind get serverKind => ServerKind.detect(_serverUrl);
  bool get busy => _busy;
  String? get error => _error;

  KikoeruApi get api => _api;

  /// 启动时恢复会话；没有会话且允许游客时自动游客登录。
  ///
  /// 该方法是**网络流程**：校验 token / 静默重登 / 游客登录。启动时应先
  /// [restoreLocal] 渲染首帧，再在首帧之后调用本方法，避免弱网白屏。
  Future<void> initialize() {
    return _initialization ??= _initialize();
  }

  Future<void>? _initialization;

  /// 仅从本地安全存储恢复会话（不发起网络请求，毫秒级）。
  ///
  /// - 有未过期 token：直接进入 authenticated / guest，随后由 [initialize]
  ///   在后台校验；
  /// - 无 token：状态置为 unauthenticated，由 UI 提供匿名浏览或登录入口。
  Future<void> restoreLocal() async {
    _serverUrl = KikoeruApi.normalizeBaseUrl(_settings.serverUrl);
    _api.configure(baseUrl: _serverUrl);
    final stored = await SecureStore.instance.read(StorageKeys.secureToken);
    final session = AuthSession.fromStored(stored);
    if (session != null && !session.isExpired) {
      _session = session;
      _api.setToken(session.token);
      _status = session.user.isGuest
          ? AuthStatus.guest
          : AuthStatus.authenticated;
    } else {
      _session = null;
      _api.setToken(null);
      _status = AuthStatus.unauthenticated;
    }
    notifyListeners();
  }

  Future<void> _initialize() async {
    try {
      if (_status == AuthStatus.initializing) {
        await restoreLocal();
      }
      final session = _session;
      if (session != null && !session.isExpired) {
        final validated = await _validateSessionWithTimeout(session);
        if (validated) {
          _status = session.user.isGuest
              ? AuthStatus.guest
              : AuthStatus.authenticated;
          notifyListeners();
          return;
        }
      }
      // token 失效：尝试用保存的凭据静默登录
      final relogged = await _silentRelogin();
      if (relogged) return;
      if (_settings.autoGuestLogin) {
        await continueAsGuest(showError: false);
      } else {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
      }
    } catch (error) {
      debugPrint('[auth] 初始化失败，降级为未登录: $error');
      if (!isAuthenticated) {
        _status = AuthStatus.unauthenticated;
        notifyListeners();
      }
    }
  }

  /// 校验 token；网络不可用或超时时保留本地会话（离线可用）。
  Future<bool> _validateSessionWithTimeout(AuthSession session) async {
    try {
      return await _validateSession(session).timeout(
        const Duration(seconds: 8),
        onTimeout: () {
          debugPrint('[auth] token 校验超时，保留本地会话');
          return true;
        },
      );
    } on TimeoutException {
      return true;
    }
  }

  Future<bool> _validateSession(AuthSession session) async {
    try {
      final valid = await _api.validateToken();
      if (!valid) {
        // validateToken 在 401 时返回 false（不抛异常），必须清掉残留会话
        _session = null;
        _api.setToken(null);
      }
      return valid;
    } on ApiException catch (e) {
      if (e.isAuthorization) {
        _session = null;
        _api.setToken(null);
        return false;
      }
      // 网络异常时保留本地会话，避免离线状态下登出
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> _silentRelogin() async {
    final name = await SecureStore.instance.read(StorageKeys.secureUserName);
    final password = await SecureStore.instance.read(
      StorageKeys.securePassword,
    );
    if (name == null || password == null || name.isEmpty) return false;
    if (name.toLowerCase() == ApiDefaults.guestName &&
        password == ApiDefaults.guestPassword) {
      return continueAsGuest(showError: false);
    }
    try {
      final session = await _api.login(name, password);
      await _applySession(session, rememberPassword: true);
      return true;
    } catch (_) {
      _session = null;
      _api.setToken(null);
      return false;
    }
  }

  Future<bool> login(
    String name,
    String password, {
    bool rememberPassword = true,
  }) async {
    if (_busy) return false;
    _setBusy(true);
    try {
      final session = await _api.login(name, password);
      await _applySession(session, rememberPassword: rememberPassword);
      if (rememberPassword) {
        await SecureStore.instance.write(StorageKeys.securePassword, password);
      }
      return true;
    } on ApiException catch (e) {
      _error = e.friendlyMessage;
      return false;
    } catch (e) {
      _error = '登录失败：$e';
      return false;
    } finally {
      _setBusy(false);
    }
  }

  /// ASMR One 的游客模式。
  Future<bool> continueAsGuest({bool showError = true}) async {
    if (_busy) return false;
    _setBusy(true);
    try {
      final session = await _api.guestLogin();
      await _applySession(session, rememberPassword: false, guest: true);
      await SecureStore.instance.write(
        StorageKeys.secureUserName,
        ApiDefaults.guestName,
      );
      await SecureStore.instance.write(
        StorageKeys.securePassword,
        ApiDefaults.guestPassword,
      );
      return true;
    } on ApiException catch (e) {
      if (showError) _error = e.friendlyMessage;
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    } catch (e) {
      if (showError) _error = '游客登录失败：$e';
      _status = AuthStatus.unauthenticated;
      notifyListeners();
      return false;
    } finally {
      _setBusy(false);
    }
  }

  Future<void> logout() async {
    await _clearStoredCredentials();
    _session = null;
    _api.setToken(null);
    _status = AuthStatus.unauthenticated;
    notifyListeners();
    if (_settings.autoGuestLogin) {
      await continueAsGuest(showError: false);
    }
  }

  /// 切换服务器：保存地址并重新登录。
  Future<bool> changeServer(
    String url, {
    String? name,
    String? password,
  }) async {
    final normalized = KikoeruApi.normalizeBaseUrl(url);
    if (normalized == _serverUrl) {
      if (name != null && password != null) {
        return login(name, password);
      }
      return true;
    }
    _serverUrl = normalized;
    _settings.serverUrl = normalized;
    _api.configure(baseUrl: normalized);
    _api.setToken(null);
    await SecureStore.instance.write(StorageKeys.secureServerUrl, normalized);
    await _clearStoredCredentials();
    _session = null;
    _status = AuthStatus.initializing;
    notifyListeners();
    if (name != null && password != null && name.isNotEmpty) {
      return login(name, password);
    }
    if (_settings.autoGuestLogin &&
        ServerKind.detect(normalized) == ServerKind.asmrOne) {
      return continueAsGuest(showError: false);
    }
    _status = AuthStatus.unauthenticated;
    notifyListeners();
    return true;
  }

  Future<void> _applySession(
    AuthSession session, {
    required bool rememberPassword,
    bool guest = false,
  }) async {
    _session = session;
    _api.setToken(session.token);
    _status = guest || session.user.isGuest
        ? AuthStatus.guest
        : AuthStatus.authenticated;
    _error = null;
    await SecureStore.instance.write(
      StorageKeys.secureToken,
      _sessionToStoredString(session),
    );
    await SecureStore.instance.write(StorageKeys.secureServerUrl, _serverUrl);
    if (rememberPassword && !guest) {
      // 用户主动登录时保存用户名/密码用于静默续期
      await SecureStore.instance.write(
        StorageKeys.secureUserName,
        session.user.name,
      );
    }
    notifyListeners();
  }

  String _sessionToStoredString(AuthSession session) =>
      jsonEncode(session.toJson());

  /// 401 时的静默恢复。
  Future<void> _handleUnauthorized() async {
    if (_busy) return;
    final restored = await _silentRelogin();
    if (restored) return;
    if (_settings.autoGuestLogin) {
      await continueAsGuest(showError: false);
    }
    if (!isAuthenticated) {
      _status = AuthStatus.unauthenticated;
      _error = '登录状态已失效，请重新登录';
      notifyListeners();
    }
  }

  Future<void> _clearStoredCredentials() async {
    await SecureStore.instance.delete(StorageKeys.secureToken);
    await SecureStore.instance.delete(StorageKeys.secureUserName);
    await SecureStore.instance.delete(StorageKeys.securePassword);
  }

  /// 保存密码（仅在用户主动登录时调用）。
  Future<void> rememberCredentials(String name, String password) async {
    await SecureStore.instance.write(StorageKeys.secureUserName, name);
    await SecureStore.instance.write(StorageKeys.securePassword, password);
  }

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  void _setBusy(bool value) {
    _busy = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _api.onUnauthorized = null;
    super.dispose();
  }
}
