import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../features/auth/data/models.dart';

/// Where the session lives between app launches.
abstract class TokenStore {
  Future<void> save(TokenPair pair);
  Future<String?> access();
  Future<String?> refresh();

  /// The last known profile, so the app opens signed in even when offline.
  Future<Me?> user();
  Future<void> saveUser(Me me);
  Future<void> clear();
}

/// Android Keystore-backed storage (flutter_secure_storage).
class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;
  static const _access = 'access_token';
  static const _refresh = 'refresh_token';
  static const _user = 'user';

  @override
  Future<void> save(TokenPair pair) async {
    await _storage.write(key: _access, value: pair.accessToken);
    await _storage.write(key: _refresh, value: pair.refreshToken);
    await saveUser(pair.user);
  }

  @override
  Future<String?> access() => _storage.read(key: _access);

  @override
  Future<String?> refresh() => _storage.read(key: _refresh);

  @override
  Future<Me?> user() async {
    final raw = await _storage.read(key: _user);
    if (raw == null) return null;
    try {
      return Me.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> saveUser(Me me) => _storage.write(key: _user, value: jsonEncode(me.toJson()));

  @override
  Future<void> clear() async {
    await _storage.delete(key: _access);
    await _storage.delete(key: _refresh);
    await _storage.delete(key: _user);
  }
}

/// In-memory store for tests.
class MemoryTokenStore implements TokenStore {
  String? _accessToken;
  String? _refreshToken;
  Me? _me;

  @override
  Future<void> save(TokenPair pair) async {
    _accessToken = pair.accessToken;
    _refreshToken = pair.refreshToken;
    _me = pair.user;
  }

  @override
  Future<String?> access() async => _accessToken;

  @override
  Future<String?> refresh() async => _refreshToken;

  @override
  Future<Me?> user() async => _me;

  @override
  Future<void> saveUser(Me me) async => _me = me;

  @override
  Future<void> clear() async {
    _accessToken = null;
    _refreshToken = null;
    _me = null;
  }
}
