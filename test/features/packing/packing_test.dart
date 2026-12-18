import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/theme/app_colors.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/packing/packing_repository.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository, itemJson;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

class FakePackingRepository implements PackingRepository {
  final items = <PackingItem>[];
  var _next = 0;

  @override
  Future<List<PackingItem>> list(String tripId) async => [...items];

  @override
  Future<PackingItem> add(String tripId, String title) async {
    final item = PackingItem(id: 'p${_next++}', title: title, checked: false, checkedByName: null);
    items.add(item);
    return item;
  }

  @override
  Future<PackingItem> setChecked(String tripId, String id, bool checked) async {
    final i = items.indexWhere((p) => p.id == id);
    final item = PackingItem(
      id: id,
      title: items[i].title,
      checked: checked,
      checkedByName: checked ? 'An' : null,
    );
    items[i] = item;
    return item;
  }

  @override
  Future<void> remove(String tripId, String id) async => items.removeWhere((p) => p.id == id);
}

Future<(AppHarness, FakePackingRepository, FakeItineraryRepository)> openPacking(
  WidgetTester tester, {
  String role = 'owner',
  List<PackingItem> existing = const [],
}) async {
  final itinerary = FakeItineraryRepository(
    trip: tripJson(id: 't1', role: role),
  );
  final packing = FakePackingRepository()..items.addAll(existing);
  final harness = AppHarness(
    tester,
    today: DateTime(2026, 12, 20),
    overrides: [
      itineraryRepositoryProvider.overrideWithValue(itinerary),
      tripCacheProvider.overrideWithValue(MemoryTripCache()),
      tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
      packingRepositoryProvider.overrideWithValue(packing),
    ],
  );
  await harness.open('/trips/t1');
  await harness.tapText('Đồ mang');
  return (harness, packing, itinerary);
}

void main() {
  testWidgets('packing_add_tick_and_remove', (tester) async {
    final (h, repo, _) = await openPacking(tester);
    expect(find.textContaining('Chưa có món nào'), findsOneWidget);
    final addButton = tester.widget<IconButton>(find.byKey(const Key('packing.add')));
    expect(addButton.style?.foregroundColor?.resolve(const {}), Colors.white);
    expect(addButton.style?.backgroundColor?.resolve(const {}), AppColors.blue);
    // Nothing typed yet: the button is off.
    expect(addButton.onPressed, isNull);

    await tester.enterText(find.byKey(const Key('packing.input')), '  Sạc dự phòng ');
    await tester.pump();
    expect(tester.widget<IconButton>(find.byKey(const Key('packing.add'))).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('packing.add')));
    await tester.pumpAndSettle();
    expect(find.text('Sạc dự phòng'), findsOneWidget);
    expect(repo.items.single.title, 'Sạc dự phòng');
    expect(find.text('Đã chuẩn bị 0/1'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Đã chuẩn bị 1/1'), findsOneWidget);
    expect(find.text('An đã chuẩn bị'), findsOneWidget);

    await tester.tap(find.byKey(const Key('packing.remove.p0')));
    await tester.pumpAndSettle();
    expect(find.text('Sạc dự phòng'), findsNothing);
    expect(repo.items, isEmpty);
  });

  testWidgets('packing_viewer_reads_only', (tester) async {
    await openPacking(
      tester,
      role: 'viewer',
      existing: const [PackingItem(id: 'x', title: 'Áo mưa', checked: false, checkedByName: null)],
    );
    expect(find.text('Áo mưa'), findsOneWidget);
    expect(find.byKey(const Key('packing.input')), findsNothing);
    expect(find.byKey(const Key('packing.remove.x')), findsNothing);
    final box = tester.widget<Checkbox>(find.byType(Checkbox));
    expect(box.onChanged, isNull);
  });

  testWidgets('packing_auto_refreshes_on_15s_changes_poll', (tester) async {
    final (_, repo, itinerary) = await openPacking(tester);
    expect(find.textContaining('Chưa có món nào'), findsOneWidget);

    repo.items.add(
      const PackingItem(id: 'p99', title: 'Áo mưa', checked: true, checkedByName: 'Bình'),
    );
    itinerary.pending.add({
      'trip': null,
      'items': <Object>[],
      'deleted_item_ids': <String>[],
      'members_changed': false,
      'packing_changed': true,
    });

    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(find.text('Áo mưa'), findsOneWidget);
    expect(find.text('Bình đã chuẩn bị'), findsOneWidget);
  });

  test('suggested_start_follows_the_last_item', () {
    Item item(String start, [String? end]) =>
        Item.fromJson(itemJson('i$start', start: start, end: end));
    expect(suggestedStart(const []), ClockTime.hm(8, 0));
    expect(suggestedStart([item('09:00', '10:30'), item('07:00')]), ClockTime.hm(10, 30));
    expect(suggestedStart([item('13:00')]), ClockTime.hm(14, 0));
    expect(suggestedStart([item('23:30')]), ClockTime.hm(23, 0));
  });

  test('total_cost_ignores_items_without_cost', () {
    Item item(String id, int? cost) => Item.fromJson({...itemJson(id), 'est_cost_vnd': cost});
    expect(totalCost([item('a', null)]), isNull);
    expect(totalCost([item('a', 50000), item('b', null), item('c', 20000)]), 70000);
  });
}
