import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/core/config.dart';
import 'package:planterago/core/links.dart';
import 'package:planterago/core/router/app_router.dart';
import 'package:planterago/features/auth/data/auth_repository.dart';
import 'package:planterago/features/auth/data/google_auth.dart';
import 'package:planterago/features/auth/data/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/profile/profile_repository.dart';
import 'package:planterago/features/provinces/visited_repository.dart';
import 'package:planterago/main.dart';

import '../../core/fake_adapter.dart';
import '../../support/fake_photos.dart';
import '../auth/auth_screens_test.dart' show FakeAuthRepository, FakeGoogleAuth;
import '../provinces/province_map_test.dart' show FakeVisitedRepository;

Me me({bool hasPassword = true, bool hasGoogle = false, String name = 'An'}) =>
    Me.fromJson({...meJson(name: name), 'has_password': hasPassword, 'has_google': hasGoogle});

class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository(this.current);

  Me current;
  final calls = <String>[];
  ApiError? passwordError;

  @override
  Future<Me> updateProfile({
    String? displayName,
    String? avatarKey,
    bool removeAvatar = false,
  }) async {
    calls.add('update $displayName $avatarKey $removeAvatar');
    current = Me.fromJson({...current.toJson(), 'display_name': ?displayName});
    return current;
  }

  @override
  Future<void> changePassword({String? currentPassword, required String newPassword}) async {
    calls.add('password $currentPassword $newPassword');
    if (passwordError != null) throw passwordError!;
    current = Me.fromJson({...current.toJson(), 'has_password': true});
  }

  @override
  Future<void> deleteAccount({String? password, String? idToken}) async {
    calls.add('delete $password $idToken');
  }
}

class FakeLinks implements LinkOpener {
  final opened = <Uri>[];

  @override
  Future<bool> open(Uri uri) async {
    opened.add(uri);
    return true;
  }
}

class Harness {
  Harness(this.tester, Me user)
    : profile = FakeProfileRepository(user),
      auth = FakeAuthRepository(),
      store = MemoryTokenStore() {
    auth.meOverride = user;
  }

  final WidgetTester tester;
  final FakeProfileRepository profile;
  final FakeAuthRepository auth;
  final MemoryTokenStore store;
  final google = FakeGoogleAuth();
  final links = FakeLinks();
  final photos = FakePhotos();

  late final ProviderContainer container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(store),
      tripCacheProvider.overrideWithValue(MemoryTripCache()),
      authRepositoryProvider.overrideWithValue(auth),
      googleAuthProvider.overrideWithValue(google),
      profileRepositoryProvider.overrideWithValue(profile),
      linkOpenerProvider.overrideWithValue(links),
      ...photos.overrides,
      visitedRepositoryProvider.overrideWithValue(FakeVisitedRepository()),
    ],
  );

  String get location => container.read(routerProvider).state.uri.toString();

  /// Signed in as the harness user, on the "Tôi" tab (or [path]).
  Future<void> open([String path = '/me']) async {
    addTearDown(container.dispose);
    // A phone screen (360 x 800 logical pixels).
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await store.save(
      TokenPair(accessToken: 'a', refreshToken: 'r', expiresIn: 900, user: profile.current),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PlanteraGoApp()),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    container.read(routerProvider).go(path);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(String text) async {
    if (find.text(text).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        find.text(text),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('old account can defer, read policies and delete without accepting', (tester) async {
    final user = Me.fromJson({...meJson(), 'terms_version': 2});
    final h = Harness(tester, user);
    await h.open('/trips/new');
    expect(h.location, startsWith('/terms'));
    await h.tapKey('terms.read');
    expect(h.links.opened.last, Uri.parse('$publicWebUrl/terms'));
    await h.tapKey('terms.later');
    expect(h.location, '/me');
    await h.tapText('Chính sách quyền riêng tư');
    expect(h.links.opened.last, Uri.parse('$publicWebUrl/privacy'));
    await h.tapText('Điều khoản sử dụng');
    expect(h.location, startsWith('/terms'));
    await h.tapKey('terms.later');
    await h.tapText('Xoá tài khoản');
    expect(h.location, '/me/delete');
    expect(h.auth.calls.where((c) => c.startsWith('terms')), isEmpty);
  });

  testWidgets('accepted account can re-open the terms without a new prompt', (tester) async {
    final h = Harness(tester, me());
    await h.open();
    await h.tapText('Điều khoản sử dụng');
    expect(h.links.opened.last, Uri.parse('$publicWebUrl/terms'));
    expect(h.location, '/me');
  });

  testWidgets('me screen shows profile and actions', (tester) async {
    final h = Harness(tester, me(name: 'Bình'));
    await h.open();

    expect(find.text('Bình'), findsOneWidget);
    expect(find.text('an@example.com'), findsOneWidget);
    expect(find.text('Tỉnh/thành đã đến'), findsOneWidget);
    expect(find.text('Đổi mật khẩu'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xoá tài khoản'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Xoá tài khoản'), findsOneWidget);
  });

  testWidgets('avatar preview stays local until save', (tester) async {
    final h = Harness(tester, me());
    await h.open();
    await h.tapKey('me.edit');
    await h.tapText('Đổi ảnh');
    await h.tapText('Gỡ ảnh');
    await h.tapText('Đổi ảnh');
    expect(h.photos.uploads, isEmpty);
    expect(h.profile.calls, isEmpty);
    await h.tapKey('profile.save');
    expect(h.photos.uploads, ['avatar']);
    expect(h.profile.calls, ['update null avatar/1.png false']);
  });

  testWidgets('edit_profile_saves_name', (tester) async {
    final h = Harness(tester, me());
    await h.open();

    await h.tapKey('me.edit');
    await tester.enterText(find.byKey(const Key('profile.name')), '  Chi  ');
    await h.tapKey('profile.save');

    expect(h.profile.calls, ['update Chi null false']);
    expect(h.location, '/me');
    expect(find.text('Chi'), findsOneWidget);
  });

  testWidgets('change_password_requires_current_for_password_accounts', (tester) async {
    final h = Harness(tester, me());
    await h.open();

    await h.tapText('Đổi mật khẩu');
    expect(find.byKey(const Key('password.current')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('password.current')), 'matkhaucu1');
    await tester.enterText(find.byKey(const Key('password.new')), 'matkhaumoi1');
    await tester.enterText(find.byKey(const Key('password.confirm')), 'matkhaumoi1');
    await h.tapKey('password.submit');

    expect(h.profile.calls, ['password matkhaucu1 matkhaumoi1']);
    expect(find.text('Đã đổi mật khẩu'), findsOneWidget);
    expect(h.location, '/me');
  });

  testWidgets('change_password_shows_wrong_password', (tester) async {
    final h = Harness(tester, me());
    h.profile.passwordError = const ApiError(
      code: 'wrong_password',
      message: 'Mật khẩu hiện tại không đúng',
      status: 400,
    );
    await h.open();

    await h.tapText('Đổi mật khẩu');
    await tester.enterText(find.byKey(const Key('password.current')), 'saisai123');
    await tester.enterText(find.byKey(const Key('password.new')), 'matkhaumoi1');
    await tester.enterText(find.byKey(const Key('password.confirm')), 'matkhaumoi1');
    await h.tapKey('password.submit');

    expect(find.text('Mật khẩu hiện tại không đúng'), findsOneWidget);
  });

  testWidgets('change_password_hides_current_field_for_google_only', (tester) async {
    final h = Harness(tester, me(hasPassword: false, hasGoogle: true));
    await h.open();

    await h.tapText('Đặt mật khẩu');
    expect(find.text('Đặt mật khẩu'), findsWidgets);
    expect(find.byKey(const Key('password.current')), findsNothing);
    await tester.enterText(find.byKey(const Key('password.new')), 'matkhaumoi1');
    await tester.enterText(find.byKey(const Key('password.confirm')), 'matkhaumoi1');
    await h.tapKey('password.submit');

    expect(h.profile.calls, ['password null matkhaumoi1']);
    expect(find.text('Đã đặt mật khẩu'), findsOneWidget);
  });

  testWidgets('delete_account_requires_typing_confirmation', (tester) async {
    final h = Harness(tester, me());
    await h.open();

    await h.tapText('Xoá tài khoản');
    final button = find.byKey(const Key('delete.submit'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.enterText(find.byKey(const Key('delete.password')), 'matkhau123');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    await h.tapKey('delete.submit');
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.textContaining('chuyển cho thành viên khác'),
      ),
      findsOneWidget,
    );
    final cache = h.container.read(tripCacheProvider);
    await cache.write('t1', const CachedTrip(tripJson: {}, itemsJson: [], serverTime: 't'));
    await h.tapKey('delete.confirm');

    expect(h.profile.calls, ['delete matkhau123 null']);
    expect(await cache.read('t1'), isNull);
    expect(await h.store.access(), isNull);
    expect(h.location, startsWith('/login'));
    expect(find.text('Tài khoản của bạn đã được xoá'), findsOneWidget);
  });

  testWidgets('delete_account_google_only_reauths_with_google', (tester) async {
    final h = Harness(tester, me(hasPassword: false, hasGoogle: true));
    await h.open();

    await h.tapText('Xoá tài khoản');
    expect(find.byKey(const Key('delete.password')), findsNothing);
    final button = find.byKey(const Key('delete.submit'));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await h.tapKey('delete.google');
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    await h.tapKey('delete.submit');
    await h.tapKey('delete.confirm');

    expect(h.profile.calls, ['delete null google-id-token']);
    expect(h.location, startsWith('/login'));
  });

  testWidgets('logout_clears_and_goes_to_login', (tester) async {
    final h = Harness(tester, me());
    await h.open();

    await h.tapText('Đăng xuất');
    await h.tapKey('logout.confirm');

    expect(await h.store.access(), isNull);
    expect(h.auth.calls, contains('logout'));
    expect(h.location, startsWith('/login'));
  });

  testWidgets('deletion guidance opens without starting an account deletion', (tester) async {
    final h = Harness(tester, me());
    await h.open();
    await h.tapText('Xoá tài khoản');
    await h.tapText('Xoá dữ liệu nhưng giữ tài khoản');
    await h.tapText('Xem thời gian lưu giữ dữ liệu');
    expect(h.links.opened, [
      Uri.parse('$publicWebUrl/delete-data'),
      Uri.parse('$publicWebUrl/privacy#luu-giu'),
    ]);
    expect(h.profile.calls, isEmpty);
    expect(await h.store.access(), isNotNull);
  });

  testWidgets('privacy_link_opens_public_url', (tester) async {
    final h = Harness(tester, me());
    await h.open();

    await h.tapText('Chính sách quyền riêng tư');

    expect(h.links.opened, [Uri.parse('$publicWebUrl/privacy')]);
  });
}
