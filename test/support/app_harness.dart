import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/core/format.dart';
import 'package:planterago/core/router/app_router.dart';
import 'package:planterago/features/auth/data/auth_repository.dart';
import 'package:planterago/features/auth/data/models.dart';
import 'package:planterago/main.dart';

import '../core/fake_adapter.dart';
import '../features/auth/auth_screens_test.dart' show FakeAuthRepository;

/// Runs the whole app signed in, on a phone-sized screen, with the given fakes.
class AppHarness {
  AppHarness(this.tester, {this.overrides = const [], DateTime? today})
    : today = today ?? DateTime(2027, 1, 2);

  final WidgetTester tester;
  final List<Override> overrides;
  final DateTime today;
  final store = MemoryTokenStore();
  final auth = FakeAuthRepository();

  late final ProviderContainer container = ProviderContainer(
    overrides: [
      tokenStoreProvider.overrideWithValue(store),
      authRepositoryProvider.overrideWithValue(auth),
      todayProvider.overrideWithValue(today),
      ...overrides,
    ],
  );

  String get location => container.read(routerProvider).state.uri.toString();

  Future<void> open(String path, {bool signedIn = true}) async {
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    if (signedIn) await store.save(TokenPair.fromJson(tokenPairJson()));
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PlanteraGoApp()),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await go(path);
  }

  Future<void> go(String path) async {
    container.read(routerProvider).go(path);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(String key) => tap(find.byKey(Key(key)));

  Future<void> tapText(String text) => tap(find.text(text).last);

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(String key, String text) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.enterText(find.byKey(Key(key)), text);
    await tester.pump();
  }
}
