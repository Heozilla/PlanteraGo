import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/models.dart';
import '../config.dart';
import 'api_error.dart';
import 'token_store.dart';

/// Builds the Dio used for every API call: adds the access token, and on a 401 refreshes the
/// session once (even when several requests fail together) and retries them.
///
/// When the refresh token is rejected the tokens are cleared and [onSessionExpired] fires, so
/// the app can go back to the login screen.
Dio buildApiClient({
  required String baseUrl,
  required TokenStore store,
  HttpClientAdapter? adapter,
  void Function()? onSessionExpired,
}) {
  final options = BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 20),
    contentType: Headers.jsonContentType,
    responseType: ResponseType.json,
  );
  // Refresh calls and retries bypass the interceptor: a queued interceptor must never wait on
  // a request that goes through its own queue.
  final plain = Dio(options);
  final dio = Dio(options);
  if (adapter != null) {
    plain.httpClientAdapter = adapter;
    dio.httpClientAdapter = adapter;
  }
  dio.interceptors.add(_AuthInterceptor(store, plain, onSessionExpired));
  return dio;
}

/// Runs an API call and turns any Dio failure into an [ApiError].
Future<T> apiCall<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on DioException catch (e) {
    throw ApiError.fromDio(e);
  }
}

const _retriedKey = 'auth_retried';
const _refreshableCodes = {'token_expired', 'unauthorized'};

class _AuthInterceptor extends QueuedInterceptor {
  _AuthInterceptor(this._store, this._plain, this._onSessionExpired);

  final TokenStore _store;
  final Dio _plain;
  final void Function()? _onSessionExpired;

  static bool _isAuthPath(RequestOptions options) => options.path.startsWith('/auth/');

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (!_isAuthPath(options) ||
        options.path == '/auth/logout' ||
        options.path == '/auth/password/change') {
      final token = await _store.access();
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
    }
    handler.next(options);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final options = err.requestOptions;
    if (!_shouldRefresh(err)) return handler.next(err);

    final sent = options.headers['Authorization'];
    var token = await _store.access();
    if (token == null || 'Bearer $token' == sent) {
      // Nobody refreshed since this request left: refresh now.
      final refreshed = await _refresh(options);
      if (refreshed is ApiError) {
        return handler.reject(DioException(requestOptions: options, error: refreshed));
      }
      token = refreshed as String;
    }
    try {
      final retry = options.copyWith(
        headers: {...options.headers, 'Authorization': 'Bearer $token'},
        extra: {...options.extra, _retriedKey: true},
      );
      handler.resolve(await _plain.fetch<dynamic>(retry));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  bool _shouldRefresh(DioException err) {
    final options = err.requestOptions;
    if (err.response?.statusCode != 401 || _isAuthPath(options)) return false;
    if (options.extra[_retriedKey] == true) return false;
    final data = err.response?.data;
    final code = data is Map && data['error'] is Map ? (data['error'] as Map)['code'] : null;
    return _refreshableCodes.contains(code);
  }

  /// Returns the new access token, or the [ApiError] to fail the request with.
  Future<Object> _refresh(RequestOptions failed) async {
    final refreshToken = await _store.refresh();
    if (refreshToken == null) return _expire();
    try {
      final response = await _plain.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
      );
      final pair = TokenPair.fromJson(response.data!);
      await _store.save(pair);
      return pair.accessToken;
    } on DioException catch (e) {
      final error = ApiError.fromDio(e);
      // Offline or server trouble: keep the session and let the user retry.
      if (error.status != 400 && error.status != 401) return error;
      return _expire();
    }
  }

  Future<ApiError> _expire() async {
    await _store.clear();
    _onSessionExpired?.call();
    return ApiError.sessionExpired;
  }
}

/// Session changes detected by API calls outside the sign-in flow.
class SessionEvents {
  final _controller = StreamController<void>.broadcast();
  final _terms = StreamController<int>.broadcast();

  Stream<void> get expired => _controller.stream;
  Stream<int> get termsRequired => _terms.stream;

  void expire() => _controller.add(null);

  void dispose() {
    _controller.close();
    _terms.close();
  }
}

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

/// Overridden in tests with a fake adapter; null means real HTTP.
final httpAdapterProvider = Provider<HttpClientAdapter?>((ref) => null);

final sessionEventsProvider = Provider<SessionEvents>((ref) {
  final events = SessionEvents();
  ref.onDispose(events.dispose);
  return events;
});

final apiClientProvider = Provider<Dio>((ref) {
  final events = ref.watch(sessionEventsProvider);
  final dio = buildApiClient(
    baseUrl: apiBaseUrl,
    store: ref.watch(tokenStoreProvider),
    adapter: ref.watch(httpAdapterProvider),
    onSessionExpired: events.expire,
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onError: (error, handler) {
        final api = ApiError.fromDio(error);
        if (api.code == 'terms_required' || api.code == 'terms_version_changed') {
          final version = api.extra?['terms_version'];
          if (version is int && !events._terms.isClosed) events._terms.add(version);
        }
        handler.next(error);
      },
    ),
  );
  return dio;
});
