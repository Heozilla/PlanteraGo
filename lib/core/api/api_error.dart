import 'package:dio/dio.dart';

/// An error to show the user: the backend sends `{"error": {"code", "message", ...}}` with a
/// Vietnamese message, so screens can display [message] as is and branch on [code].
class ApiError implements Exception {
  const ApiError({
    required this.code,
    required this.message,
    this.status = 0,
    this.extra,
  });

  final String code;
  final String message;

  /// HTTP status, or 0 when the request never got an answer.
  final int status;

  /// Other fields of the error body, e.g. `current` for a version conflict.
  final Map<String, dynamic>? extra;

  static const network = ApiError(code: 'network', message: 'Không có kết nối mạng');
  static const sessionExpired = ApiError(
    code: 'session_expired',
    message: 'Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại',
    status: 401,
  );

  factory ApiError.fromDio(DioException e) {
    final inner = e.error;
    if (inner is ApiError) return inner;
    switch (e.type) {
      case DioExceptionType.connectionError:
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return network;
      default:
        break;
    }
    final response = e.response;
    if (response == null) {
      return const ApiError(code: 'unknown', message: 'Có lỗi xảy ra, vui lòng thử lại');
    }
    final status = response.statusCode ?? 0;
    final data = response.data;
    if (data is Map && data['error'] is Map) {
      final body = Map<String, dynamic>.from(data['error'] as Map);
      final code = body.remove('code');
      final message = body.remove('message');
      if (code is String && message is String) {
        return ApiError(
          code: code,
          message: message,
          status: status,
          extra: body.isEmpty ? null : body,
        );
      }
    }
    return ApiError(
      code: 'server_error',
      message: 'Máy chủ đang gặp sự cố, vui lòng thử lại sau',
      status: status,
    );
  }

  @override
  String toString() => 'ApiError($status $code: $message)';
}
