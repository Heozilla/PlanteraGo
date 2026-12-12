import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/core/router/app_router.dart';
import 'package:planterago/features/auth/auth_controller.dart';
import 'package:planterago/features/auth/data/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/main.dart';

import '../../core/fake_adapter.dart';

class Backend {
  Backend();

  final calls = <String>[];
  bool acceptLogin = true;

  late final adapter = FakeAdapter((request) async {
    calls.add('${request.method} ${request.path}');
    switch (request.path) {
      case '/me':
        return request.headers['Authorization'] == 'Bearer access-2'
            ? FakeResponse(200, meJson())
            : FakeResponse(401, apiError('unauthorized', 'Vui lòng đăng nhập'));
      case '/auth/login':
        return acceptLogin
            ? FakeResponse(200, tokenPairJson(name: 'Bình'))
            : FakeResponse(401, apiError('invalid_credentials', 'Email hoặc mật khẩu không đúng'));
      case '/auth/register':
        return FakeResponse(201, tokenPairJson(name: 'Mới'));
      case '/auth/logout':
        return const FakeResponse(204);
      case '/auth/refresh':
        return FakeResponse(401, apiError('invalid_refresh', 'Phiên không hợp lệ'));
    }
    return FakeResponse(404, apiError('not_found', 'Không tìm thấy'));
  });
}

ProviderContainer containerFor(Backend backend, TokenStore store, {TripCache? cache}) =>
    ProviderContainer(
      overrides: [
        tokenStoreProvider.overrideWithValue(store),
        httpAdapterProvider.overrideWithValue(backend.adapter),
        tripCacheProvider.overrideWithValue(cache ?? MemoryTripCache()),
      ],
    );

const cachedTrip = CachedTrip(tripJson: {'id': 't1'}, itemsJson: [], serverTime: '2027-01-01');

void main() {
  test('no stored token means logged out, without calling the API', () async {
    final backend = Backend();
    final container = containerFor(backend, MemoryTokenStore());
    addTearDown(container.dispose);

    expect(await container.read(authControllerProvider.future), isNull);
    expect(backend.calls, isEmpty);
  });

  test('stored token restores the session from /me', () async {
    final backend = Backend();
    final store = MemoryTokenStore();
    await store.save(TokenPair.fromJson(tokenPairJson()));
    final container = containerFor(backend, store);
    addTearDown(container.dispose);

    final me = await container.read(authControllerProvider.future);

    expect(me?.displayName, 'An');
    expect(backend.calls, ['GET /me']);
  });

  test('login, then logout clears tokens and calls the API', () async {
    final backend = Backend();
    final store = MemoryTokenStore();
    final container = containerFor(backend, store);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);

    await container.read(authControllerProvider.notifier).login('binh@example.com', 'matkhau123');
    expect(container.read(authControllerProvider).value?.displayName, 'Bình');
    expect(await store.access(), 'access-2');

    await container.read(authControllerProvider.notifier).logout();
    expect(container.read(authControllerProvider).value, isNull);
    expect(await store.access(), isNull);
    expect(backend.calls, contains('POST /auth/logout'));
  });

  test('logout_forgets_cached_trips', () async {
    final backend = Backend();
    final cache = MemoryTripCache();
    final container = containerFor(backend, MemoryTokenStore(), cache: cache);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);
    await container.read(authControllerProvider.notifier).login('binh@example.com', 'matkhau123');
    await cache.write('t1', cachedTrip);

    await container.read(authControllerProvider.notifier).logout();

    expect(cache.data, isEmpty);
  });

  test('deleted_account_forgets_cached_trips', () async {
    final backend = Backend();
    final cache = MemoryTripCache();
    final container = containerFor(backend, MemoryTokenStore(), cache: cache);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);
    await cache.write('t1', cachedTrip);

    await container.read(authControllerProvider.notifier).signOutLocally();

    expect(cache.data, isEmpty);
  });

  test('rejected_session_forgets_cached_trips', () async {
    final backend = Backend();
    final store = MemoryTokenStore();
    await store.save(TokenPair.fromJson(tokenPairJson(access: 'access-old')));
    final cache = MemoryTripCache();
    await cache.write('t1', cachedTrip);
    final container = containerFor(backend, store, cache: cache);
    addTearDown(container.dispose);

    expect(await container.read(authControllerProvider.future), isNull);

    expect(cache.data, isEmpty);
  });

  test('failed login surfaces the API message and stays logged out', () async {
    final backend = Backend()..acceptLogin = false;
    final container = containerFor(backend, MemoryTokenStore());
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);

    await expectLater(
      container.read(authControllerProvider.notifier).login('a@example.com', 'sai'),
      throwsA(predicate((e) => e.toString().contains('Email hoặc mật khẩu không đúng'))),
    );
    expect(container.read(authControllerProvider).value, isNull);
  });

  test('expired session (refresh rejected) logs the user out', () async {
    final backend = Backend();
    final store = MemoryTokenStore();
    await store.save(TokenPair.fromJson(tokenPairJson(access: 'stale', refresh: 'old')));
    final container = containerFor(backend, store);
    addTearDown(container.dispose);

    expect(await container.read(authControllerProvider.future), isNull);
    expect(await store.refresh(), isNull);
  });

  testWidgets('splash goes to login when logged out; protected routes redirect', (tester) async {
    final backend = Backend();
    final container = containerFor(backend, MemoryTokenStore());
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PlanteraGoApp()),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).state.uri.path, '/login');

    container.read(routerProvider).go('/join?code=ABC234');
    await tester.pumpAndSettle();
    final uri = container.read(routerProvider).state.uri;
    expect(uri.path, '/login');
    expect(uri.queryParameters['from'], '/join?code=ABC234');
  });

  testWidgets('logged-in user lands on trips tab, sees both tabs, returns to "from"', (
    tester,
  ) async {
    final backend = Backend();
    final store = MemoryTokenStore();
    final container = containerFor(backend, store);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PlanteraGoApp()),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    container.read(routerProvider).go('/login?from=%2Fme');
    await tester.pumpAndSettle();

    // Dio uses real timers: run the call outside the widget test's fake clock.
    await tester.runAsync(
      () => container.read(authControllerProvider.notifier).login('binh@example.com', 'matkhau123'),
    );
    await tester.pumpAndSettle();

    expect(container.read(routerProvider).state.uri.path, '/me');
    expect(find.text('Chuyến đi'), findsWidgets);
    expect(find.text('Tôi'), findsWidgets);

    await tester.tap(find.text('Chuyến đi').last);
    await tester.pumpAndSettle();
    expect(container.read(routerProvider).state.uri.path, '/trips');
    expect(find.byType(NavigationBar), findsOneWidget);
  });
}
