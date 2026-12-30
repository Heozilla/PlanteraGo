import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/core/router/app_router.dart';
import 'package:planterago/features/auth/data/auth_repository.dart';
import 'package:planterago/features/auth/data/google_auth.dart';
import 'package:planterago/features/auth/data/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/main.dart';

import '../../core/fake_adapter.dart';

class FakeAuthRepository implements AuthRepository {
  final calls = <String>[];
  ApiError? loginError;
  ApiError? resetError;
  ApiError? termsError;
  bool needsTerms = false;
  Me? meOverride;

  TokenPair _pair(String name) => TokenPair.fromJson({
    ...tokenPairJson(name: name),
    if (needsTerms)
      'user': {...meJson(name: name), 'accepted_terms_version': null, 'terms_accepted_at': null},
  });

  @override
  Future<Me> acceptTerms(int version) async {
    calls.add('terms $version');
    if (termsError != null) throw termsError!;
    needsTerms = false;
    return _pair('An').user;
  }

  @override
  Future<TokenPair> login(String email, String password) async {
    calls.add('login $email $password');
    if (loginError != null) throw loginError!;
    return _pair('An');
  }

  @override
  Future<TokenPair> register(String email, String password, String displayName) async {
    calls.add('register $email $password $displayName');
    return _pair(displayName);
  }

  @override
  Future<TokenPair> google(String idToken) async {
    calls.add('google $idToken');
    return _pair('Google');
  }

  @override
  Future<void> forgotPassword(String email) async => calls.add('forgot $email');

  @override
  Future<void> resetPassword(String email, String code, String newPassword) async {
    calls.add('reset $email $code $newPassword');
    if (resetError != null) throw resetError!;
  }

  @override
  Future<Me> me() async => meOverride ?? _pair('An').user;

  @override
  Future<void> logout(String refreshToken) async => calls.add('logout');
}

class FakeGoogleAuth implements GoogleAuth {
  String? token = 'google-id-token';
  int calls = 0;

  @override
  Future<String?> idToken() async {
    calls++;
    return token;
  }

  @override
  Future<void> signOut() async {}
}

class Harness {
  Harness(this.tester);

  final WidgetTester tester;
  final repo = FakeAuthRepository();
  final google = FakeGoogleAuth();
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(MemoryTokenStore()),
      tripCacheProvider.overrideWithValue(MemoryTripCache()),
      authRepositoryProvider.overrideWithValue(repo),
      googleAuthProvider.overrideWithValue(google),
    ],
  );

  String get location => container.read(routerProvider).state.uri.toString();

  /// Starts the app, waits out the splash, then opens [path].
  Future<void> open(String path) async {
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PlanteraGoApp()),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    container.read(routerProvider).go(path);
    await tester.pumpAndSettle();
  }

  Future<void> enter(String key, String text) async {
    await tester.enterText(find.byKey(Key(key)), text);
  }

  Future<void> tapKey(String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('login_validates_email_and_password', (tester) async {
    final h = Harness(tester);
    await h.open('/login');

    await h.enter('login.email', 'khong-phai-email');
    await h.enter('login.password', '123');
    await h.tapKey('login.submit');

    expect(find.text('Email không hợp lệ'), findsOneWidget);
    expect(find.text('Mật khẩu tối thiểu 8 ký tự'), findsOneWidget);
    expect(h.repo.calls, isEmpty);
  });

  testWidgets('login_shows_server_error_message', (tester) async {
    final h = Harness(tester);
    h.repo.loginError = const ApiError(
      code: 'invalid_credentials',
      message: 'Email hoặc mật khẩu không đúng',
      status: 401,
    );
    await h.open('/login');

    await h.enter('login.email', 'an@example.com');
    await h.enter('login.password', 'matkhau123');
    await h.tapKey('login.submit');

    expect(find.text('Email hoặc mật khẩu không đúng'), findsOneWidget);
    expect(h.location, startsWith('/login'));
  });

  testWidgets('login_success_goes_to_trips', (tester) async {
    final h = Harness(tester);
    await h.open('/login');

    await h.enter('login.email', '  An@Example.com ');
    await h.enter('login.password', 'matkhau123');
    await h.tapKey('login.submit');

    expect(h.repo.calls, ['login An@Example.com matkhau123']);
    expect(h.location, '/trips');
  });

  testWidgets('login_returns_to_from_location', (tester) async {
    final h = Harness(tester);
    await h.open('/join?code=ABC234');
    expect(h.location, startsWith('/login?from='));

    await h.enter('login.email', 'an@example.com');
    await h.enter('login.password', 'matkhau123');
    await h.tapKey('login.submit');

    expect(h.location, '/trips/join?code=ABC234');
  });

  testWidgets('register_validates_fields', (tester) async {
    final h = Harness(tester);
    await h.open('/register');

    await h.enter('register.name', '   ');
    await h.enter('register.email', 'sai');
    await h.enter('register.password', 'matkhau123');
    await h.enter('register.confirm', 'matkhau999');
    await h.tapKey('register.submit');

    expect(find.text('Vui lòng nhập tên hiển thị'), findsOneWidget);
    expect(find.text('Email không hợp lệ'), findsOneWidget);
    expect(find.text('Mật khẩu nhập lại không khớp'), findsOneWidget);
    expect(h.repo.calls, isEmpty);
  });

  testWidgets('registration requires explicit acceptance before opening trips', (tester) async {
    final h = Harness(tester);
    h.repo.needsTerms = true;
    await h.open('/login');
    await h.tapKey('login.toRegister');
    expect(h.location, startsWith('/register'));

    await h.enter('register.name', ' Bình ');
    await h.enter('register.email', 'binh@example.com');
    await h.enter('register.password', 'matkhau123');
    await h.enter('register.confirm', 'matkhau123');
    await h.tapKey('register.submit');

    expect(h.repo.calls, ['register binh@example.com matkhau123 Bình']);
    expect(h.location, startsWith('/terms'));
    final accept = find.descendant(
      of: find.byKey(const Key('terms.accept')),
      matching: find.byType(FilledButton),
    );
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await h.tapKey('terms.check');
    await h.tapKey('terms.accept');
    expect(h.repo.calls.last, 'terms 1');
    expect(h.location, '/trips');
  });

  testWidgets('Google sign-in keeps an invitation through a failed acceptance and retry', (
    tester,
  ) async {
    final h = Harness(tester);
    h.repo.needsTerms = true;
    h.repo.termsError = ApiError.network;
    await h.open('/join?code=ABC234');
    await h.tapKey('login.google');
    expect(h.location, startsWith('/terms'));
    await h.tapKey('terms.check');
    await h.tapKey('terms.accept');
    expect(find.text(ApiError.network.message), findsOneWidget);
    expect(h.location, startsWith('/terms'));
    h.repo.termsError = null;
    await h.tapKey('terms.accept');
    expect(h.location, '/trips/join?code=ABC234');
  });

  testWidgets('forgot_flow_two_steps', (tester) async {
    final h = Harness(tester);
    await h.open('/login');
    await h.tapKey('login.forgot');
    expect(h.location, startsWith('/forgot'));

    await h.enter('forgot.email', 'an@example.com');
    await h.tapKey('forgot.send');
    expect(h.repo.calls, ['forgot an@example.com']);
    expect(find.textContaining('an@example.com'), findsWidgets);

    await h.enter('forgot.code', '12345');
    await h.enter('forgot.password', 'matkhaumoi1');
    await h.enter('forgot.confirm', 'matkhaumoi1');
    await h.tapKey('forgot.reset');
    expect(find.text('Mã gồm 6 chữ số'), findsOneWidget);

    await h.enter('forgot.code', '123456');
    await h.tapKey('forgot.reset');

    expect(h.repo.calls.last, 'reset an@example.com 123456 matkhaumoi1');
    expect(find.text('Đã đổi mật khẩu, hãy đăng nhập'), findsOneWidget);
    expect(h.location, '/login');
  });

  testWidgets('forgot_shows_wrong_code_message', (tester) async {
    final h = Harness(tester);
    h.repo.resetError = const ApiError(
      code: 'invalid_code',
      message: 'Mã không đúng hoặc đã hết hạn',
      status: 400,
    );
    await h.open('/forgot');
    await h.enter('forgot.email', 'an@example.com');
    await h.tapKey('forgot.send');

    await h.enter('forgot.code', '000000');
    await h.enter('forgot.password', 'matkhaumoi1');
    await h.enter('forgot.confirm', 'matkhaumoi1');
    await h.tapKey('forgot.reset');

    expect(find.text('Mã không đúng hoặc đã hết hạn'), findsOneWidget);
    expect(h.location, startsWith('/forgot'));
  });

  testWidgets('google_button_calls_loginWithGoogle', (tester) async {
    final h = Harness(tester);
    await h.open('/login');

    await h.tapKey('login.google');

    expect(h.google.calls, 1);
    expect(h.repo.calls, ['google google-id-token']);
    expect(h.location, '/trips');
  });

  testWidgets('google_cancel_stays_on_login', (tester) async {
    final h = Harness(tester);
    h.google.token = null;
    await h.open('/login');

    await h.tapKey('login.google');

    expect(h.repo.calls, isEmpty);
    expect(h.location, startsWith('/login'));
  });
}
