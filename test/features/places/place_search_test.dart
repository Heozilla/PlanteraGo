import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/features/places/place_search_sheet.dart';
import 'package:planterago/features/places/places_repository.dart';
import 'package:planterago/features/trips/models.dart';

class FakePlacesRepository implements PlacesRepository {
  final calls = <String>[];
  final tokens = <String?>[];
  ApiError? failWith;

  @override
  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    double? lat,
    double? lng,
    String? sessionToken,
  }) async {
    calls.add('autocomplete $query');
    tokens.add(sessionToken);
    if (failWith != null) throw failWith!;
    return const [
      PlaceSuggestion(googlePlaceId: 'g1', mainText: 'Chợ Đà Lạt', secondaryText: 'Lâm Đồng'),
    ];
  }

  @override
  Future<List<PlaceSuggestion>> search(
    String query, {
    String? type,
    double? lat,
    double? lng,
  }) async {
    calls.add('search $query $type');
    if (failWith != null) throw failWith!;
    return const [
      PlaceSuggestion(
        googlePlaceId: 'g2',
        mainText: 'Quán Bánh Căn',
        secondaryText: 'Đà Lạt',
        distanceKm: 1.2,
      ),
    ];
  }

  @override
  Future<Place> details(String googlePlaceId, {String? sessionToken}) async {
    calls.add('details $googlePlaceId');
    tokens.add(sessionToken);
    return Place(googlePlaceId: googlePlaceId, name: 'Chợ Đà Lạt', lat: 11.9, lng: 108.4);
  }
}

Future<(Place? Function(), ProviderContainer)> openSheet(
  WidgetTester tester,
  FakePlacesRepository repo,
) async {
  final container = ProviderContainer(
    overrides: [placesRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  Place? picked;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async => picked = await showPlaceSearchSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (() => picked, container);
}

void main() {
  testWidgets('search_debounces_and_uses_session_token', (tester) async {
    final repo = FakePlacesRepository();
    final (picked, _) = await openSheet(tester, repo);

    for (final text in ['c', 'ch', 'chợ', 'chợ ', 'chợ đ']) {
      await tester.enterText(find.byKey(const Key('place.query')), text);
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(repo.calls, ['autocomplete chợ đ']);
    await tester.tap(find.text('Chợ Đà Lạt'));
    await tester.pumpAndSettle();

    expect(repo.calls.last, 'details g1');
    expect(repo.tokens, hasLength(2));
    expect(repo.tokens.first, isNotNull);
    expect(repo.tokens.first, repo.tokens.last);
    expect(picked()?.name, 'Chợ Đà Lạt');
  });

  testWidgets('category_chip_searches_then_fetches_details', (tester) async {
    final repo = FakePlacesRepository();
    final (picked, _) = await openSheet(tester, repo);

    await tester.tap(find.byKey(const Key('place.category.food')));
    await tester.pumpAndSettle();

    expect(repo.calls, ['search quán ăn ngon restaurant']);
    expect(find.textContaining('1,2 km · Đà Lạt'), findsOneWidget);
    await tester.tap(find.text('Quán Bánh Căn'));
    await tester.pumpAndSettle();
    // Search hits have no coordinates: tapping one fetches its details.
    expect(repo.calls.last, 'details g2');
    expect(picked()?.googlePlaceId, 'g2');
  });

  testWidgets('quota_error_shows_message', (tester) async {
    final repo = FakePlacesRepository()
      ..failWith = const ApiError(
        code: 'daily_quota_exceeded',
        message: 'Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai',
        status: 429,
      );
    await openSheet(tester, repo);

    await tester.enterText(find.byKey(const Key('place.query')), 'phở');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('Hôm nay bạn đã tìm quá nhiều, thử lại ngày mai'), findsOneWidget);
  });
}
