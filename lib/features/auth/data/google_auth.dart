import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/api/api_error.dart';
import '../../../core/config.dart';

/// Gets a Google ID token for the backend. Replaced by a fake in tests.
abstract class GoogleAuth {
  /// The ID token, or null when the user closed the Google dialog.
  Future<String?> idToken();
  Future<void> signOut();
}

class PluginGoogleAuth implements GoogleAuth {
  Future<void>? _init;

  Future<void> _ready() {
    if (googleWebClientId.isEmpty) {
      throw const ApiError(
        code: 'google_sign_in_unavailable',
        message: 'Đăng nhập bằng Google chưa được cấu hình trong bản cài này',
      );
    }
    return _init ??= GoogleSignIn.instance.initialize(serverClientId: googleWebClientId);
  }

  @override
  Future<String?> idToken() async {
    await _ready();
    try {
      final account = await GoogleSignIn.instance.authenticate();
      return account.authentication.idToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        return null;
      }
      throw ApiError(
        code: 'google_sign_in_failed',
        message: 'Không đăng nhập được bằng Google, vui lòng thử lại',
        extra: {'detail': e.code.name},
      );
    }
  }

  @override
  Future<void> signOut() async {
    if (_init == null) return;
    try {
      await GoogleSignIn.instance.signOut();
    } on Object {
      // Signing out of Google is best effort; our own session is already gone.
    }
  }
}

final googleAuthProvider = Provider<GoogleAuth>((ref) => PluginGoogleAuth());
