import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/features/itinerary/item_form_sheet.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/itinerary/trip_detail_controller.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

Map<String, dynamic> itemJson(
  String id, {
  String day = '2027-01-01',
  String start = '08:00',
  String? end,
  String kind = 'sightseeing',
  String? title,
  String? note,
  int version = 1,
}) => {
  'id': id,
  'day': day,
  'start_time': start,
  'end_time': end,
  'kind': kind,
  'title': title ?? 'Mục $id',
  'place': null,
  'note': note,
  'est_cost_vnd': null,
  'created_by_name': 'An',
  'version': version,
  'updated_at': '2026-12-01T00:00:00Z',
};

class FakeItineraryRepository implements ItineraryRepository {
  FakeItineraryRepository({required this.trip, List<Map<String, dynamic>>? items})
    : items = {for (final i in items ?? <Map<String, dynamic>>[]) i['id'] as String: i};

  Map<String, dynamic> trip;
  final Map<String, Map<String, dynamic>> items;
  final sinceSeen = <String>[];
  var _clock = 0;

  /// Queued answers for the next `changes` polls (after the first load).
  final pending = <Object>[];
  ApiError? nextUpdateError;
  final updates = <Map<String, dynamic>>[];

  String _now() => '2027-01-01T00:00:${(_clock++).toString().padLeft(2, '0')}+00:00';

  @override
  Future<ChangesPayload> changes(String tripId, String since) async {
    sinceSeen.add(since);
    if (since == sinceTheBeginning) {
      return ChangesPayload.fromJson({
        'server_time': _now(),
        'trip': trip,
        'items': items.values.toList(),
        'deleted_item_ids': <String>[],
        'members_changed': true,
      });
    }
    if (pending.isEmpty) {
      return ChangesPayload.fromJson({
        'server_time': _now(),
        'trip': null,
        'items': <Object>[],
        'deleted_item_ids': <String>[],
        'members_changed': false,
      });
    }
    final next = pending.removeAt(0);
    if (next is ApiError) throw next;
    return ChangesPayload.fromJson({'server_time': _now(), ...next as Map<String, dynamic>});
  }

  @override
  Future<Item> create(String tripId, ItemDraft draft) async {
    final json = {...itemJson('new${items.length}'), ...draft.toCreate(), 'place': null};
    items[json['id'] as String] = json;
    return Item.fromJson(json);
  }

  @override
  Future<Item> update(
    String tripId,
    String itemId, {
    required int version,
    required Map<String, dynamic> changes,
  }) async {
    updates.add({'version': version, ...changes});
    final error = nextUpdateError;
    if (error != null) {
      nextUpdateError = null;
      throw error;
    }
    final json = {...items[itemId]!, ...changes, 'version': version + 1};
    items[itemId] = json;
    return Item.fromJson(json);
  }

  @override
  Future<void> delete(String tripId, String itemId) async => items.remove(itemId);
}

class Setup {
  Setup(
    WidgetTester tester, {
    String role = 'owner',
    List<Map<String, dynamic>>? items,
    FakeItineraryRepository? repo,
  }) : itinerary =
           repo ??
           FakeItineraryRepository(
             trip: tripJson(id: 't1', role: role),
             items: items,
           ) {
    harness = AppHarness(
      tester,
      today: DateTime(2026, 12, 20),
      overrides: [
        itineraryRepositoryProvider.overrideWithValue(itinerary),
        tripCacheProvider.overrideWithValue(cache),
        tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
      ],
    );
  }

  final FakeItineraryRepository itinerary;
  final cache = MemoryTripCache();
  late final AppHarness harness;

  WidgetTester get tester => harness.tester;

  Future<void> open() => harness.open('/trips/t1');
}

void main() {
  testWidgets('tabs_one_per_trip_day_with_vietnamese_labels', (tester) async {
    final s = Setup(tester);
    await s.open();

    expect(find.text('Ngày 1 · T6 01/01'), findsOneWidget);
    expect(find.text('Ngày 2 · T7 02/01'), findsOneWidget);
    expect(find.text('Ngày 3 · CN 03/01'), findsOneWidget);
    expect(find.text('Lịch trình'), findsOneWidget);
    expect(find.text('Chi tiêu'), findsOneWidget);
    expect(find.text('Nhóm'), findsOneWidget);
  });

  testWidgets('viewer_sees_no_add_or_edit_controls', (tester) async {
    final s = Setup(
      tester,
      role: 'viewer',
      items: [itemJson('a', title: 'Chợ Đà Lạt')],
    );
    await s.open();

    expect(find.byKey(const Key('item.add')), findsNothing);
    expect(find.byKey(const Key('trip.edit')), findsNothing);
    await s.harness.tapText('Chợ Đà Lạt');
    expect(find.byKey(const Key('item.save')), findsNothing);
    expect(find.text('Thêm bởi An'), findsOneWidget);
  });

  testWidgets('items_sorted_and_overlap_warning_icon', (tester) async {
    final s = Setup(
      tester,
      items: [
        itemJson('a', start: '09:00', end: '10:00', title: 'A'),
        itemJson('b', start: '07:00', end: '08:00', title: 'B'),
        itemJson('c', start: '09:30', title: 'C'),
        itemJson('d', day: '2027-01-02', start: '09:30', title: 'Ngày khác'),
      ],
    );
    await s.open();

    double top(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(top('B'), lessThan(top('A')));
    expect(top('A'), lessThan(top('C')));
    expect(find.byKey(const Key('item.overlap.a')), findsOneWidget);
    expect(find.byKey(const Key('item.overlap.c')), findsOneWidget);
    expect(find.byKey(const Key('item.overlap.b')), findsNothing);
    expect(find.text('Ngày khác'), findsNothing);
  });

  testWidgets('poller_applies_updates_and_deletions_every_15s', (tester) async {
    final s = Setup(
      tester,
      items: [
        itemJson('a', title: 'Cũ'),
        itemJson('b', title: 'Sẽ xoá'),
      ],
    );
    await s.open();
    expect(find.text('Cũ'), findsOneWidget);
    final firstServerTime = s.itinerary.sinceSeen.length;

    s.itinerary.pending.add({
      'trip': null,
      'items': [itemJson('a', title: 'Mới sửa', version: 2)],
      'deleted_item_ids': ['b'],
      'members_changed': false,
    });
    await tester.pump(const Duration(seconds: 14));
    expect(find.text('Cũ'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('Mới sửa'), findsOneWidget);
    expect(find.text('Sẽ xoá'), findsNothing);
    expect(s.itinerary.sinceSeen.length, firstServerTime + 1);
    expect(s.itinerary.sinceSeen.last, isNot(sinceTheBeginning));
    expect(s.cache.data['t1']!.itemsJson.map((j) => j['title']), ['Mới sửa']);
  });

  for (final signOut in [false, true]) {
    testWidgets('late poll cannot restore a trip after ${signOut ? "account switch" : "leaving"}', (
      tester,
    ) async {
      final repo = _DelayedPoll();
      final s = Setup(tester, repo: repo);
      await s.open();
      final controller = s.harness.container.read(tripDetailProvider('t1').notifier);
      final poll = controller.poll();
      if (signOut) {
        await s.cache.setUser('other');
      } else {
        await s.cache.remove('t1');
      }
      repo.resume.complete();
      await poll;
      expect(await s.cache.read('t1'), isNull);
    });
  }

  testWidgets('poller_kicked_out_on_403', (tester) async {
    final s = Setup(tester);
    await s.open();

    s.itinerary.pending.add(const ApiError(code: 'forbidden', message: 'x', status: 403));
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(s.harness.location, '/trips');
    expect(find.text('Bạn không còn ở trong chuyến đi này'), findsOneWidget);
    expect(s.cache.data.containsKey('t1'), isFalse);
  });

  testWidgets('item_save_409_shows_latest_and_keeps_user_input', (tester) async {
    final s = Setup(tester, items: [itemJson('a', title: 'Gốc')]);
    s.itinerary.nextUpdateError = ApiError(
      code: 'version_conflict',
      message: 'x',
      status: 409,
      extra: {'current': itemJson('a', title: 'Của người khác', version: 2)},
    );
    await s.open();

    await s.harness.tapText('Gốc');
    await s.harness.enter('item.title', 'Của tôi');
    await s.harness.tapKey('item.save');

    expect(find.text('Có người vừa sửa mục này'), findsOneWidget);
    expect(find.byKey(const Key('item.conflict.mine')), findsOneWidget);
    expect(find.text('Của tôi'), findsWidgets);
    await s.harness.tapText('Tải lại');

    final title = tester.widget<TextField>(
      find.descendant(of: find.byKey(const Key('item.title')), matching: find.byType(TextField)),
    );
    expect(title.controller!.text, 'Của người khác');

    await s.harness.enter('item.title', 'Của tôi lần 2');
    await s.harness.tapKey('item.save');
    expect(s.itinerary.updates.last['version'], 2);
    expect(find.text('Của tôi lần 2'), findsOneWidget);
  });

  testWidgets('add_item_validates_times_then_saves', (tester) async {
    final s = Setup(tester);
    await s.open();

    await s.harness.tapKey('item.add');
    await s.harness.enter('item.title', 'Ăn sáng');
    tester
        .state<ItemFormSheetState>(find.byType(ItemFormSheet))
        .setTimes(ClockTime.hm(9, 0), ClockTime.hm(8, 0));
    await tester.pumpAndSettle();
    await s.harness.tapKey('item.save');
    expect(find.text('Giờ kết thúc không được trước giờ bắt đầu'), findsOneWidget);

    tester
        .state<ItemFormSheetState>(find.byType(ItemFormSheet))
        .setTimes(ClockTime.hm(7, 30), ClockTime.hm(8, 0));
    await tester.pumpAndSettle();
    await s.harness.tapKey('item.save');

    expect(find.text('Ăn sáng'), findsOneWidget);
    expect(find.text('07:30\n08:00'), findsOneWidget);
  });

  testWidgets('item_form_asks_before_discarding_typed_input', (tester) async {
    final s = Setup(tester);
    await s.open();

    // Nothing typed: back closes the sheet straight away.
    await s.harness.tapKey('item.add');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ItemFormSheet), findsNothing);

    await s.harness.tapKey('item.add');
    await s.harness.enter('item.title', 'Ăn sáng');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ thay đổi?'), findsOneWidget);

    await tester.tap(find.text('Tiếp tục sửa'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemFormSheet), findsOneWidget);
    expect(find.text('Ăn sáng'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await s.harness.tapKey('item.discard');
    expect(find.byType(ItemFormSheet), findsNothing);
  });

  testWidgets('add_button_only_on_itinerary_tab', (tester) async {
    final s = Setup(tester);
    await s.open();
    expect(find.byKey(const Key('item.add')), findsOneWidget);

    // On the members tab the button would cover the last member's menu.
    await tester.tap(find.text('Nhóm'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('item.add')), findsNothing);

    await tester.tap(find.text('Lịch trình'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('item.add')), findsOneWidget);
  });

  testWidgets('initial 404 removes the cached copy before any polling', (tester) async {
    const gone = ApiError(code: 'trip_not_found', message: 'gone', status: 404);
    final s = Setup(tester, repo: _FailingRepository(gone));
    s.cache.data['t1'] = CachedTrip(tripJson: tripJson(), itemsJson: [], serverTime: 't');
    await s.open();
    expect(s.cache.data, isEmpty);
  });

  testWidgets('offline_shows_cached_trip_read_only', (tester) async {
    final s = Setup(tester, repo: _FailingRepository(ApiError.network));
    s.cache.data['t1'] = CachedTrip(
      tripJson: tripJson(id: 't1', name: 'Bản lưu'),
      itemsJson: [itemJson('a', title: 'Mục đã lưu')],
      serverTime: '2026-12-01T00:00:00+00:00',
    );
    await s.open();

    expect(find.text('Đang xem bản lưu tạm – không có mạng'), findsOneWidget);
    expect(find.text('Bản lưu'), findsOneWidget);
    expect(find.text('Mục đã lưu'), findsOneWidget);
    expect(find.byKey(const Key('item.add')), findsNothing);
    expect(find.byKey(const Key('trip.edit')), findsNothing);
  });
}

class _DelayedPoll extends FakeItineraryRepository {
  _DelayedPoll() : super(trip: tripJson());
  final resume = Completer<void>();

  @override
  Future<ChangesPayload> changes(String tripId, String since) async {
    if (since != sinceTheBeginning) await resume.future;
    return super.changes(tripId, since);
  }
}

class _FailingRepository extends FakeItineraryRepository {
  _FailingRepository(this.error) : super(trip: tripJson(id: 't1'));
  final ApiError error;

  @override
  Future<ChangesPayload> changes(String tripId, String since) async => throw error;
}
