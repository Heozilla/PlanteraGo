import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/core/format.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/trips/models.dart';
import 'package:planterago/features/trips/trip_form_screen.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../../support/fake_photos.dart';

Map<String, dynamic> tripJson({
  String id = 't1',
  String name = 'Đà Lạt',
  String province = '68',
  String start = '2027-01-01',
  String end = '2027-01-03',
  String role = 'owner',
  String? cover,
  int version = 1,
}) => {
  'id': id,
  'name': name,
  'province_code': province,
  'start_date': start,
  'end_date': end,
  'cover_url': cover,
  'my_role': role,
  'member_count': 2,
  'member_avatars': [
    {'display_name': 'An', 'avatar_url': null},
    {'display_name': 'Bình', 'avatar_url': null},
  ],
  'destination': null,
  'owner_id': 'u1',
  'version': version,
  'updated_at': '2026-12-01T00:00:00Z',
};

class FakeTripsRepository implements TripsRepository {
  FakeTripsRepository([List<Map<String, dynamic>>? trips]) : trips = trips ?? [];

  List<Map<String, dynamic>> trips;
  final calls = <String>[];
  final updates = <Map<String, dynamic>>[];

  /// Next update fails with this error (then succeeds).
  ApiError? nextUpdateError;

  Map<String, dynamic> _find(String id) => trips.firstWhere((t) => t['id'] == id);

  @override
  Future<List<TripSummary>> list() async => [for (final t in trips) TripSummary.fromJson(t)];

  @override
  Future<Trip> get(String id) async => Trip.fromJson(_find(id));

  @override
  Future<Trip> create(TripDraft draft) async {
    calls.add(
      'create ${draft.name} ${draft.provinceCode} '
      '${apiDate(draft.startDate)} ${apiDate(draft.endDate)}',
    );
    final json = tripJson(
      id: 'created',
      name: draft.name,
      province: draft.provinceCode,
      start: apiDate(draft.startDate),
      end: apiDate(draft.endDate),
    );
    trips.add(json);
    return Trip.fromJson(json);
  }

  @override
  Future<Trip> update(
    String id, {
    required int version,
    required Map<String, dynamic> changes,
    bool confirmDeleteItems = false,
  }) async {
    updates.add({'version': version, ...changes, 'confirm': confirmDeleteItems});
    final error = nextUpdateError;
    if (error != null) {
      nextUpdateError = null;
      throw error;
    }
    final json = {..._find(id), ...changes, 'version': version + 1};
    trips[trips.indexWhere((t) => t['id'] == id)] = json;
    return Trip.fromJson(json);
  }

  @override
  Future<void> delete(String id) async {
    calls.add('delete $id');
    trips.removeWhere((t) => t['id'] == id);
  }

  @override
  Future<List<Member>> members(String id) async => [];
}

AppHarness harness(WidgetTester tester, FakeTripsRepository repo) => AppHarness(
  tester,
  today: DateTime(2027, 1, 10),
  overrides: [
    tripsRepositoryProvider.overrideWithValue(repo),
    tripCacheProvider.overrideWithValue(MemoryTripCache()),
  ],
);

void main() {
  const cached = CachedTrip(tripJson: {}, itemsJson: [], serverTime: 't');

  testWidgets('refresh discards only trips no longer in the account', (tester) async {
    final h = harness(tester, FakeTripsRepository([tripJson()]));
    await h.open('/trips');
    final cache = h.container.read(tripCacheProvider);
    await cache.write('t1', cached);
    await cache.write('removed', cached);
    await h.container.refresh(tripsProvider.future);
    expect(await cache.read('t1'), isNotNull);
    expect(await cache.read('removed'), isNull);
  });

  testWidgets('list_splits_upcoming_and_past', (tester) async {
    final repo = FakeTripsRepository([
      tripJson(id: 'now', name: 'Đang đi Huế', start: '2027-01-09', end: '2027-01-11'),
      tripJson(id: 'next', name: 'Sắp đi Đà Lạt', start: '2027-02-01', end: '2027-02-03'),
      tripJson(id: 'old', name: 'Đã đi Sa Pa', start: '2026-12-01', end: '2026-12-03'),
    ]);
    final h = harness(tester, repo);
    await h.open('/trips');

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Sắp tới / Đang diễn ra'), lessThan(top('Đang đi Huế')));
    expect(top('Đang đi Huế'), lessThan(top('Sắp đi Đà Lạt')));

    await tester.scrollUntilVisible(find.text('Đã đi Sa Pa'), 300);
    await tester.pumpAndSettle();
    expect(top('Sắp đi Đà Lạt'), lessThan(top('Đã qua')));
    expect(top('Đã qua'), lessThan(top('Đã đi Sa Pa')));
  });

  testWidgets('empty_state_offers_create_and_join', (tester) async {
    final h = harness(tester, FakeTripsRepository());
    await h.open('/trips');

    expect(find.text('Chưa có chuyến đi nào'), findsOneWidget);
    await h.tapText('Nhập mã phòng');
    await tester.enterText(find.byKey(const Key('join.code')), 'abc234');
    await h.tapKey('join.go');
    expect(h.location, '/trips/join?code=ABC234');

    await h.go('/trips');
    await h.tapText('Tạo chuyến đi');
    expect(h.location, '/trips/new');
  });

  testWidgets('card_shows_role_badge_and_default_gradient_cover_when_null', (tester) async {
    final repo = FakeTripsRepository([
      tripJson(id: 'a', name: 'Của tôi', role: 'owner', start: '2027-02-01', end: '2027-02-02'),
      tripJson(id: 'b', name: 'Được mời', role: 'viewer', start: '2027-02-03', end: '2027-02-04'),
    ]);
    final h = harness(tester, repo);
    await h.open('/trips');

    expect(find.text('Chủ chuyến'), findsOneWidget);
    expect(find.text('Chỉ xem'), findsOneWidget);
    expect(find.byKey(const Key('trip.defaultCover')), findsNWidgets(2));
    expect(find.text('01/02 – 02/02/2027'), findsOneWidget);
    expect(find.text('Lâm Đồng'), findsNWidgets(2));

    await h.tapText('Của tôi');
    expect(h.location, '/trips/a');
  });

  test('form_rejects_end_before_start_past_start_and_over_365_days', () {
    final start = DateTime(2027, 1, 1);
    expect(
      validateTripDates(start, DateTime(2026, 12, 31)),
      'Ngày kết thúc không được trước ngày bắt đầu',
    );
    expect(validateTripDates(start, DateTime(2027, 1, 31)), isNull);
    expect(validateTripDates(start, DateTime(2028, 1, 1)), 'Chuyến đi dài tối đa 365 ngày');
    expect(validateTripDates(start, DateTime(2027, 12, 31)), isNull);
    expect(
      validateTripDates(start, DateTime(2027, 1, 2), earliest: DateTime(2027, 1, 2)),
      'Ngày đi không được ở trong quá khứ',
    );
    expect(validateTripDates(start, DateTime(2027, 1, 2), earliest: start), isNull);
    expect(validateTripDates(null, null), 'Vui lòng chọn ngày đi và ngày về');
  });

  testWidgets('create_form_validates_then_creates', (tester) async {
    final repo = FakeTripsRepository();
    final h = harness(tester, repo);
    await h.open('/trips/new');

    await h.tapKey('trip.save');
    expect(find.text('Vui lòng nhập tên chuyến đi'), findsOneWidget);
    expect(find.text('Vui lòng chọn tỉnh/thành'), findsOneWidget);
    expect(find.text('Vui lòng chọn ngày đi và ngày về'), findsOneWidget);

    await h.enter('trip.name', '  Phượt Hà Giang  ');
    await h.tapKey('trip.province');
    await tester.enterText(find.byKey(const Key('province.search')), 'tuyen');
    await tester.pumpAndSettle();
    await h.tapText('Tuyên Quang');
    final form = tester.state<TripFormScreenState>(find.byType(TripFormScreen));
    form.setDates(DateTime(2027, 3, 1), DateTime(2027, 3, 4));
    await tester.pumpAndSettle();
    expect(find.text('01/03 – 04/03/2027 · 4 ngày'), findsOneWidget);
    await h.tapKey('trip.save');

    expect(repo.calls, ['create Phượt Hà Giang 08 2027-03-01 2027-03-04']);
    expect(h.location, '/trips/created');
  });

  testWidgets('dates_picked_in_two_compact_calendars_past_days_disabled', (tester) async {
    final h = harness(tester, FakeTripsRepository());
    await h.open('/trips/new');

    await h.tapKey('trip.dates');
    expect(find.text('Chọn ngày đi'), findsOneWidget);
    // Today is 10/01/2027: tapping the 9th does nothing, so the start stays the 10th.
    await tester.tap(find.text('9'));
    await tester.pumpAndSettle();
    await h.tapText('Tiếp');
    expect(find.text('Chọn ngày về'), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.pumpAndSettle();
    await h.tapText('Xong');
    expect(find.text('10/01 – 15/01/2027 · 6 ngày'), findsOneWidget);

    // Changing it: the end picker starts from the chosen start day.
    await h.tapKey('trip.dates');
    await tester.tap(find.text('12'));
    await tester.pumpAndSettle();
    await h.tapText('Tiếp');
    await h.tapText('Xong');
    expect(find.text('12/01 – 15/01/2027 · 4 ngày'), findsOneWidget);
  });

  testWidgets('cover preview stays local and retry reuses the uploaded cover', (tester) async {
    final repo = FakeTripsRepository([tripJson()]);
    repo.nextUpdateError = const ApiError(code: 'network', message: 'Thử lại');
    final photos = FakePhotos();
    final h = AppHarness(
      tester,
      overrides: [
        tripsRepositoryProvider.overrideWithValue(repo),
        tripCacheProvider.overrideWithValue(MemoryTripCache()),
        ...photos.overrides,
      ],
    );
    await h.open('/trips/t1/edit');
    await h.tapText('Thêm ảnh bìa');
    await h.tapText('Đổi ảnh bìa');
    expect(photos.uploads, isEmpty);
    await h.tapKey('trip.save');
    expect(repo.updates.single['cover_key'], 'trip_cover/1.png');
    await h.tapKey('trip.save');
    expect(repo.updates.last['cover_key'], 'trip_cover/1.png');
    expect(photos.uploads, ['trip_cover']);
    expect(h.location, '/trips/t1');
  });

  testWidgets('edit_conflict_409_shows_reload_dialog', (tester) async {
    final repo = FakeTripsRepository([tripJson(id: 't1', name: 'Đà Lạt', version: 3)]);
    final current = tripJson(id: 't1', name: 'Đà Lạt mộng mơ', version: 4);
    repo.nextUpdateError = ApiError(
      code: 'version_conflict',
      message: 'Có người vừa sửa',
      status: 409,
      extra: {'current': current},
    );
    final h = harness(tester, repo);
    await h.open('/trips/t1/edit');

    await h.enter('trip.name', 'Đà Lạt 3 ngày');
    await h.tapKey('trip.save');

    expect(find.text('Có người vừa sửa chuyến đi này'), findsOneWidget);
    await h.tapText('Tải lại');
    expect(find.text('Đà Lạt mộng mơ'), findsWidgets);
    expect(repo.updates.single['version'], 3);

    await h.enter('trip.name', 'Đà Lạt 3 ngày');
    await h.tapKey('trip.save');
    expect(repo.updates.last['version'], 4);
    expect(repo.updates.last['name'], 'Đà Lạt 3 ngày');
    expect(h.location, '/trips/t1');
  });

  testWidgets('shrinking_dates_asks_before_deleting_items', (tester) async {
    final repo = FakeTripsRepository([tripJson(id: 't1', start: '2027-01-01', end: '2027-01-05')]);
    repo.nextUpdateError = const ApiError(
      code: 'items_outside_range',
      message: 'Có 2 mục lịch trình nằm ngoài ngày mới của chuyến đi',
      status: 409,
      extra: {'count': 2},
    );
    final h = harness(tester, repo);
    await h.open('/trips/t1/edit');

    tester
        .state<TripFormScreenState>(find.byType(TripFormScreen))
        .setDates(DateTime(2027, 1, 1), DateTime(2027, 1, 3));
    await tester.pumpAndSettle();
    await h.tapKey('trip.save');

    expect(find.textContaining('2 mục lịch trình'), findsOneWidget);
    await h.tapKey('trip.confirmShrink');

    expect(repo.updates, hasLength(2));
    expect(repo.updates.last['confirm'], isTrue);
    expect(repo.updates.last['end_date'], '2027-01-03');
    expect(h.location, '/trips/t1');
  });

  testWidgets('viewer_cannot_open_edit_and_owner_can_delete', (tester) async {
    final repo = FakeTripsRepository([
      tripJson(id: 'v', role: 'viewer'),
      tripJson(id: 'o', role: 'owner', name: 'Xoá tôi'),
    ]);
    final h = harness(tester, repo);
    await h.open('/trips/v/edit');
    expect(find.text('Bạn chỉ có quyền xem chuyến đi này'), findsOneWidget);
    expect(find.byKey(const Key('trip.save')), findsNothing);

    await h.go('/trips/o/edit');
    final cache = h.container.read(tripCacheProvider);
    await cache.write('o', cached);
    await h.tapKey('trip.delete');
    await h.tapKey('trip.confirmDelete');
    expect(repo.calls, ['delete o']);
    expect(await cache.read('o'), isNull);
    expect(h.location, '/trips');
  });
}
