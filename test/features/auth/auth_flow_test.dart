import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/api_error.dart';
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
      case '/me/terms/accept':
        return FakeResponse(200, {
          ...meJson(),
          'terms_version': 2,
          'accepted_terms_version': 2,
          'terms_accepted_at': '2026-12-31T01:00:00Z',
        });
      case '/trips':
        if (request.method == 'POST') {
          return FakeResponse(
            403,
            apiError('terms_required', 'Đọc lại điều khoản', {'terms_version': 2}),
          );
        }
        return const FakeResponse(200, []);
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

ProviderContainer containerFor(Backend backend, TokenStore store) => ProviderContainer(
  overrides: [
    tokenStoreProvider.overrideWithValue(store),
    tripCacheProvider.overrideWithValue(MemoryTripCache()),
    httpAdapterProvider.overrideWithValue(backend.adapter),
  ],
);

void main() {
  const trip = CachedTrip(tripJson: {}, itemsJson: [], serverTime: 't');
  test('a new version during a session needs a new affirmative response', () async {
    final backend = Backend();
    final store = MemoryTokenStore();
    await store.save(TokenPair.fromJson(tokenPairJson()));
    final container = containerFor(backend, store);
    addTearDown(container.dispose);
    final me = await container.read(authControllerProvider.future);
    expect(me!.hasAcceptedTerms, isTrue);
    final dio = container.read(apiClientProvider);
    await expectLater(apiCall(() => dio.post<void>('/trips')), throwsA(isA<ApiError>()));
    await Future<void>.delayed(Duration.zero);
    final pending = container.read(authControllerProvider).value!;
    expect(pending.termsVersion, 2);
    expect(pending.hasAcceptedTerms, isFalse);
    await container.read(authControllerProvider.notifier).acceptTerms(2);
    final request = backend.adapter.requests.last;
    expect(request.path, '/me/terms/accept');
    expect(request.data, {'version': 2});
    expect(request.headers['Authorization'], 'Bearer access-2');
    final saved = (await store.user())!;
    expect(saved.termsAcceptedAt, '2026-12-31T01:00:00Z');
    expect(Me.fromJson(saved.copyWith(hasPassword: true).toJson()).hasAcceptedTerms, isTrue);
  });

  test('legacy offline profile cannot imply acceptance', () {
    final legacy = meJson()
      ..remove('terms_version')
      ..remove('accepted_terms_version')
      ..remove('terms_accepted_at');
    expect(Me.fromJson(legacy).hasAcceptedTerms, isFalse);
  });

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

    final cache = container.read(tripCacheProvider);
    await cache.write('t1', trip);
    expect(await cache.read('t1'), isNotNull);
    await container.read(authControllerProvider.notifier).logout();
    expect(await cache.read('t1'), isNull);
    expect(container.read(authControllerProvider).value, isNull);
    expect(await store.access(), isNull);
    expect(backend.calls, contains('POST /auth/logout'));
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

    final cache = container.read(tripCacheProvider);
    await cache.write('t1', trip);
    expect(await container.read(authControllerProvider.future), isNull);
    expect(await store.refresh(), isNull);
    expect(await cache.read('t1'), isNull);
  });

  test('expiry during an active session drops cached trips', () async {
    final store = MemoryTokenStore();
    await store.save(TokenPair.fromJson(tokenPairJson()));
    final container = containerFor(Backend(), store);
    addTearDown(container.dispose);
    await container.read(authControllerProvider.future);
    final cache = container.read(tripCacheProvider);
    await cache.write('t1', trip);

    container.read(sessionEventsProvider).expire();
    await Future<void>.delayed(Duration.zero);
    expect(container.read(authControllerProvider).value, isNull);
    expect(await cache.read('t1'), isNull);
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
