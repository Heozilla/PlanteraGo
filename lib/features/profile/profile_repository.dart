import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../auth/data/models.dart';

/// Profile and account endpoints. Every method throws [ApiError] on failure.
class ProfileRepository {
  ProfileRepository(this._dio);

  final Dio _dio;

  /// Changes only what is given. [removeAvatar] clears the photo.
  Future<Me> updateProfile({String? displayName, String? avatarKey, bool removeAvatar = false}) =>
      apiCall(() async {
        final response = await _dio.patch<Map<String, dynamic>>(
          '/me',
          data: {
            'display_name': ?displayName,
            if (avatarKey != null)
              'avatar_key': avatarKey
            else if (removeAvatar)
              'avatar_key': null,
          },
        );
        return Me.fromJson(response.data!);
      });

  /// [currentPassword] is null for a Google-only account setting its first password.
  /// Other devices are signed out; this one stays signed in.
  Future<void> changePassword({String? currentPassword, required String newPassword}) => apiCall(
    () => _dio.post<void>(
      '/auth/password/change',
      data: {'current_password': ?currentPassword, 'new_password': newPassword},
    ),
  );

  /// Deletes the account for good. Needs the password or a fresh Google ID token.
  Future<void> deleteAccount({String? password, String? idToken}) =>
      apiCall(() => _dio.delete<void>('/me', data: {'password': ?password, 'id_token': ?idToken}));
}

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(apiClientProvider)),
);
