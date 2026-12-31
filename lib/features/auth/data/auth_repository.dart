import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import 'models.dart';

/// Account endpoints. Every method throws [ApiError] on failure.
class AuthRepository {
  AuthRepository(this._dio);

  final Dio _dio;

  Future<TokenPair> login(String email, String password) =>
      _pair('/auth/login', {'email': email, 'password': password});

  Future<TokenPair> register(String email, String password, String displayName) =>
      _pair('/auth/register', {'email': email, 'password': password, 'display_name': displayName});

  Future<TokenPair> google(String idToken) => _pair('/auth/google', {'id_token': idToken});

  Future<Me> me() => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>('/me');
    return Me.fromJson(response.data!);
  });

  Future<Me> acceptTerms(int version) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/me/terms/accept',
      data: {'version': version},
    );
    return Me.fromJson(response.data!);
  });

  Future<void> logout(String refreshToken) =>
      apiCall(() => _dio.post<void>('/auth/logout', data: {'refresh_token': refreshToken}));

  /// Always succeeds for a well-formed email (the backend never reveals whether it exists).
  Future<void> forgotPassword(String email) =>
      apiCall(() => _dio.post<void>('/auth/password/forgot', data: {'email': email}));

  Future<void> resetPassword(String email, String code, String newPassword) => apiCall(
    () => _dio.post<void>(
      '/auth/password/reset',
      data: {'email': email, 'code': code, 'new_password': newPassword},
    ),
  );

  Future<TokenPair> _pair(String path, Map<String, Object?> body) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(path, data: body);
    return TokenPair.fromJson(response.data!);
  });
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(ref.watch(apiClientProvider)),
);
