import 'dart:convert';

/// 登录用户信息。
class AuthUser {
  const AuthUser({
    required this.name,
    this.group = 'user',
    this.email,
    this.recommenderUuid,
    this.loggedIn = true,
  });

  final String name;
  final String group;
  final String? email;
  final String? recommenderUuid;
  final bool loggedIn;

  bool get isGuest => name.toLowerCase() == 'guest';

  bool get isAdmin => group == 'admin' || group == 'owner';

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
        name: (json['name'] ?? '').toString(),
        group: (json['group'] ?? 'user').toString(),
        email: json['email']?.toString(),
        recommenderUuid: json['recommenderUuid']?.toString(),
        loggedIn: json['loggedIn'] != false,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'group': group,
        'email': email,
        'recommenderUuid': recommenderUuid,
        'loggedIn': loggedIn,
      };

  static const AuthUser anonymous = AuthUser(
    name: '未登录',
    loggedIn: false,
  );
}

/// 登录会话（token + 用户）。
class AuthSession {
  const AuthSession({
    required this.token,
    required this.user,
    this.loginAt,
    this.expiresAt,
  });

  final String token;
  final AuthUser user;
  final DateTime? loginAt;
  final DateTime? expiresAt;

  bool get isExpired {
    final expires = expiresAt;
    if (expires == null) return false;
    return DateTime.now().isAfter(expires.subtract(const Duration(minutes: 5)));
  }

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final token = (json['token'] ?? '').toString();
    final userJson = json['user'];
    return AuthSession(
      token: token,
      user: userJson is Map
          ? AuthUser.fromJson(Map<String, dynamic>.from(userJson))
          : AuthUser.anonymous,
      loginAt: DateTime.now(),
      expiresAt: _parseJwtExpiry(token),
    );
  }

  Map<String, dynamic> toJson() => {
        'token': token,
        'user': user.toJson(),
        'expiresAt': expiresAt?.toIso8601String(),
      };

  static AuthSession? fromStored(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final token = (decoded['token'] ?? '').toString();
      if (token.isEmpty) return null;
      final userJson = decoded['user'];
      return AuthSession(
        token: token,
        user: userJson is Map
            ? AuthUser.fromJson(Map<String, dynamic>.from(userJson))
            : AuthUser.anonymous,
        expiresAt: decoded['expiresAt'] == null
            ? _parseJwtExpiry(token)
            : DateTime.tryParse(decoded['expiresAt'].toString()),
      );
    } catch (_) {
      return null;
    }
  }

  /// 从 JWT payload 中解析 exp。
  static DateTime? _parseJwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length < 3) return null;
      final payload =
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final json = jsonDecode(payload);
      if (json is Map && json['exp'] is num) {
        return DateTime.fromMillisecondsSinceEpoch(
          (json['exp'] as num).toInt() * 1000,
          isUtc: true,
        ).toLocal();
      }
    } catch (_) {}
    return null;
  }
}

/// 登录状态机。
enum AuthStatus {
  initializing,
  authenticated,
  guest,
  unauthenticated,
}

/// 服务器配置。
class ServerConfig {
  const ServerConfig({
    required this.baseUrl,
    this.name,
    this.isDefault = false,
  });

  final String baseUrl;
  final String? name;
  final bool isDefault;

  ServerConfig copyWith({String? baseUrl, String? name, bool? isDefault}) =>
      ServerConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        name: name ?? this.name,
        isDefault: isDefault ?? this.isDefault,
      );
}
