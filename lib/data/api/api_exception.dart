import 'package:dio/dio.dart';

/// 错误类型，便于 UI 给出针对性的提示。
enum ApiErrorType {
  network,
  timeout,
  unauthorized,
  forbidden,
  notFound,
  rateLimited,
  server,
  parse,
  canceled,
  unknown,
}

/// 统一的 API 异常。
class ApiException implements Exception {
  ApiException(
    this.message, {
    this.type = ApiErrorType.unknown,
    this.statusCode,
    this.uri,
    this.cause,
  });

  final String message;
  final ApiErrorType type;
  final int? statusCode;
  final String? uri;
  final Object? cause;

  bool get isAuthorization =>
      type == ApiErrorType.unauthorized || statusCode == 401;

  String get friendlyMessage {
    switch (type) {
      case ApiErrorType.network:
        return '网络连接失败，请检查网络或服务器地址';
      case ApiErrorType.timeout:
        return '请求超时，请稍后重试';
      case ApiErrorType.unauthorized:
        return '登录状态已失效，请重新登录';
      case ApiErrorType.forbidden:
        return '没有访问权限';
      case ApiErrorType.notFound:
        return '资源不存在（$message）';
      case ApiErrorType.rateLimited:
        return '请求过于频繁，请稍后再试';
      case ApiErrorType.server:
        return '服务器错误（$message）';
      case ApiErrorType.parse:
        return '数据解析失败';
      case ApiErrorType.canceled:
        return '请求已取消';
      case ApiErrorType.unknown:
        return message;
    }
  }

  /// 把 DioException 转换成 ApiException。
  factory ApiException.fromDio(DioException e) {
    final status = e.response?.statusCode;
    final uri = e.requestOptions.uri.toString();
    final type = switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => ApiErrorType.timeout,
      DioExceptionType.cancel => ApiErrorType.canceled,
      DioExceptionType.connectionError => ApiErrorType.network,
      DioExceptionType.badCertificate => ApiErrorType.network,
      _ => _typeForStatus(status),
    };
    final serverMessage = _extractServerMessage(e.response?.data);
    final message =
        serverMessage ??
        switch (type) {
          ApiErrorType.timeout => 'timeout',
          ApiErrorType.network => 'network',
          _ => (status ?? e.message ?? 'unknown').toString(),
        };
    return ApiException(
      message,
      type: type,
      statusCode: status,
      uri: uri,
      cause: e,
    );
  }

  static ApiErrorType _typeForStatus(int? status) {
    if (status == null) return ApiErrorType.unknown;
    if (status == 401) return ApiErrorType.unauthorized;
    if (status == 403) return ApiErrorType.forbidden;
    if (status == 404) return ApiErrorType.notFound;
    if (status == 429) return ApiErrorType.rateLimited;
    if (status >= 500) return ApiErrorType.server;
    if (status >= 400) return ApiErrorType.server;
    return ApiErrorType.unknown;
  }

  static String? _extractServerMessage(dynamic data) {
    if (data == null) return null;
    if (data is String && data.trim().isNotEmpty) {
      return data.length > 200 ? data.substring(0, 200) : data;
    }
    if (data is Map) {
      for (final key in ['message', 'error', 'msg', 'detail']) {
        final value = data[key];
        if (value is String && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  @override
  String toString() => 'ApiException($type, $statusCode, $message)';
}
