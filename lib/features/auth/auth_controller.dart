import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../itinerary/trip_cache.dart';
import 'data/auth_repository.dart';
import 'data/google_auth.dart';
import 'data/models.dart';

/// The signed-in user, or null when signed out.
///
/// Starts from the stored session: with a stored token it asks `/me` (offline, it falls back to
/// the last known profile). Methods throw [ApiError] so screens can show the message.
class AuthController extends AsyncNotifier<Me?> {
  @override
  Future<Me?> build() async {
    final cache = ref.read(tripCacheProvider);
    final events = ref.watch(sessionEventsProvider);
    final sub = events.expired.listen((_) {
      unawaited(cache.setUser(null));
      state = const AsyncData(null);
    });
    ref.onDispose(sub.cancel);
    final terms = events.termsRequired.listen((version) {
      final me = state.value;
      if (me == null || version < (me.termsVersion ?? 0)) return;
      state = AsyncData(
        Me.fromJson({
          ...me.toJson(),
          'terms_version': version,
          'accepted_terms_version': null,
          'terms_accepted_at': null,
        }),
      );
    });
    ref.onDispose(terms.cancel);

    final user = await _restore();
    await cache.setUser(user?.id);
    return user;
  }

  Future<Me?> _restore() async {
    final store = ref.read(tokenStoreProvider);
    if (await store.access() == null) return null;
    try {
      final me = await ref.read(authRepositoryProvider).me();
      await store.saveUser(me);
      return me;
    } on ApiError catch (e) {
      if (e.code == 'network' || e.status >= 500) return store.user();
      await store.clear();
      return null;
    }
  }

  Future<void> login(String email, String password) =>
      _signIn(() => ref.read(authRepositoryProvider).login(email.trim(), password));

  Future<void> register(String email, String password, String displayName) => _signIn(
    () => ref.read(authRepositoryProvider).register(email.trim(), password, displayName.trim()),
  );

  /// Returns false when the user closed the Google dialog.
  Future<bool> loginWithGoogle() async {
    final idToken = await ref.read(googleAuthProvider).idToken();
    if (idToken == null) return false;
    await _signIn(() => ref.read(authRepositoryProvider).google(idToken));
    return true;
  }

  Future<void> refreshMe() async {
    final me = await ref.read(authRepositoryProvider).me();
    if (state.value?.id == me.id) await setMe(me);
  }

  Future<void> acceptTerms(int version) async {
    final me = await ref.read(authRepositoryProvider).acceptTerms(version);
    if (state.value?.id == me.id && state.value?.termsVersion == version) await setMe(me);
  }

  /// After the profile changed on the server.
  Future<void> setMe(Me me) async {
    await ref.read(tokenStoreProvider).saveUser(me);
    state = AsyncData(me);
  }

  /// The account no longer exists (deleted): forget the session on this device.
  Future<void> signOutLocally() async {
    await ref.read(tokenStoreProvider).clear();
    await ref.read(tripCacheProvider).setUser(null);
    unawaited(ref.read(googleAuthProvider).signOut());
    state = const AsyncData(null);
  }

  Future<void> logout() async {
    final store = ref.read(tokenStoreProvider);
    final refresh = await store.refresh();
    if (refresh != null) {
      try {
        await ref.read(authRepositoryProvider).logout(refresh);
      } on ApiError {
        // Still sign out on this device; the refresh token expires on its own.
      }
    }
    await signOutLocally();
  }

  Future<void> _signIn(Future<TokenPair> Function() call) async {
    final pair = await call();
    await ref.read(tokenStoreProvider).save(pair);
    await ref.read(tripCacheProvider).setUser(pair.user.id);
    state = AsyncData(pair.user);
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, Me?>(AuthController.new);
