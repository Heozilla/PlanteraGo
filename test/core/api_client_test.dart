import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/features/auth/data/models.dart';

import 'fake_adapter.dart';

const base = 'https://api.test/api/v1';

Future<TokenStore> storeWith({String? access = 'access-1', String? refresh = 'refresh-1'}) async {
  final store = MemoryTokenStore();
  if (access != null && refresh != null) {
    await store.save(TokenPair.fromJson(tokenPairJson(access: access, refresh: refresh)));
  }
  return store;
}

void main() {
  test('refresh_once_for_parallel_401s', () async {
    final store = await storeWith();
    final adapter = FakeAdapter((request) async {
      if (request.path == '/auth/refresh') {
        expect(request.data, {'refresh_token': 'refresh-1'});
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return FakeResponse(200, tokenPairJson());
      }
      final auth = request.headers['Authorization'];
      if (auth == 'Bearer access-2') return FakeResponse(200, {'path': request.path});
      return FakeResponse(401, apiError('token_expired', 'Phiên đăng nhập đã hết hạn'));
    });
    final dio = buildApiClient(baseUrl: base, store: store, adapter: adapter);

    final results = await Future.wait([dio.get<Object?>('/trips'), dio.get<Object?>('/me')]);

    expect(results.map((r) => (r.data as Map)['path']), ['/trips', '/me']);
    expect(adapter.callsTo('/auth/refresh'), 1);
    expect(await store.access(), 'access-2');
    expect(await store.refresh(), 'refresh-2');
    // Each request: first try with the old token, retry with the new one.
    expect(adapter.callsTo('/trips'), 2);
    expect(adapter.callsTo('/me'), 2);
  });

  test('failed_refresh_clears_tokens_and_emits_logout', () async {
    final store = await storeWith();
    var loggedOut = 0;
    final adapter = FakeAdapter((request) async {
      if (request.path == '/auth/refresh') {
        return FakeResponse(401, apiError('invalid_refresh', 'Phiên đăng nhập không hợp lệ'));
      }
      return FakeResponse(401, apiError('token_expired', 'Phiên đăng nhập đã hết hạn'));
    });
    final dio = buildApiClient(
      baseUrl: base,
      store: store,
      adapter: adapter,
      onSessionExpired: () => loggedOut++,
    );

    final error = await apiCall(() => dio.get<Object?>('/trips'))
        .then<Object?>((_) => null, onError: (Object e) => e);

    expect(error, isA<ApiError>().having((e) => e.code, 'code', 'session_expired'));
    expect(loggedOut, 1);
    expect(await store.access(), isNull);
    expect(await store.refresh(), isNull);
    expect(adapter.callsTo('/auth/refresh'), 1);
  });

  test('no refresh without a stored refresh token, nor for auth endpoints', () async {
    final store = await storeWith(access: null, refresh: null);
    final adapter = FakeAdapter(
      (request) async =>
          FakeResponse(401, apiError('invalid_credentials', 'Email hoặc mật khẩu không đúng')),
    );
    final dio = buildApiClient(baseUrl: base, store: store, adapter: adapter);

    await expectLater(
      apiCall(() => dio.post<Object?>('/auth/login', data: {'email': 'a', 'password': 'b'})),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'invalid_credentials')
            .having((e) => e.status, 'status', 401),
      ),
    );
    expect(adapter.callsTo('/auth/refresh'), 0);
    expect(adapter.requests.single.headers.containsKey('Authorization'), isFalse);
  });

  test('error_body_maps_to_ApiError', () async {
    final store = await storeWith();
    final adapter = FakeAdapter(
      (request) async => FakeResponse(
        409,
        apiError('version_conflict', 'Có người vừa sửa mục này', {
          'current': {'version': 3},
        }),
      ),
    );
    final dio = buildApiClient(baseUrl: base, store: store, adapter: adapter);

    await expectLater(
      apiCall(() => dio.patch<Object?>('/trips/1', data: {'version': 2})),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'version_conflict')
            .having((e) => e.message, 'message', 'Có người vừa sửa mục này')
            .having((e) => e.status, 'status', 409)
            .having((e) => e.extra?['current'], 'extra.current', {'version': 3}),
      ),
    );
    expect(adapter.requests.single.headers['Authorization'], 'Bearer access-1');
  });

  test('network failure maps to ApiError network', () async {
    final store = await storeWith();
    final adapter = FakeAdapter(
      (request) async =>
          throw DioException.connectionError(requestOptions: request, reason: 'offline'),
    );
    final dio = buildApiClient(baseUrl: base, store: store, adapter: adapter);

    await expectLater(
      apiCall(() => dio.get<Object?>('/trips')),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'network')
            .having((e) => e.message, 'message', 'Không có kết nối mạng'),
      ),
    );
  });

  test('unexpected bodies map to a generic server error', () async {
    final store = await storeWith();
    final adapter = FakeAdapter((request) async => const FakeResponse(502, 'Bad Gateway'));
    final dio = buildApiClient(baseUrl: base, store: store, adapter: adapter);

    await expectLater(
      apiCall(() => dio.get<Object?>('/trips')),
      throwsA(
        isA<ApiError>()
            .having((e) => e.code, 'code', 'server_error')
            .having((e) => e.status, 'status', 502),
      ),
    );
  });
}
