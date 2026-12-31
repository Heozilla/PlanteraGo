import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/members/members_repository.dart';
import 'package:planterago/features/safety/report_screen.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../core/fake_adapter.dart';
import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository, itemJson;
import '../members/members_test.dart' show FakeMembersRepository;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

AppHarness setup(WidgetTester tester, FakeAdapter adapter) => AppHarness(
  tester,
  overrides: [
    apiClientProvider.overrideWithValue(Dio()..httpClientAdapter = adapter),
    membersRepositoryProvider.overrideWithValue(FakeMembersRepository()),
    tripCacheProvider.overrideWithValue(MemoryTripCache()),
    tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
    itineraryRepositoryProvider.overrideWithValue(
      FakeItineraryRepository(
        trip: tripJson(id: 't1'),
        items: [itemJson('i1', day: '2027-01-02', title: 'Bờ hồ')],
      ),
    ),
  ],
);

Future<void> chooseReason(AppHarness h) async {
  await h.tapText('Lý do báo cáo');
  await h.tapText('Quấy rối hoặc bắt nạt');
}

void main() {
  testWidgets('select a shared item, keep feedback after failure, acknowledge only on success', (
    tester,
  ) async {
    var retry = false;
    final adapter = FakeAdapter(
      (req) async => retry
          ? const FakeResponse(204)
          : const FakeResponse(429, {
              'error': {'code': 'rate_limited', 'message': 'Thử lại sau'},
            }),
    );
    final h = setup(tester, adapter);
    await h.open('/trips/t1');
    await h.tapKey('trip.report');
    await h.tapText('Tên, ảnh bìa hoặc điểm đến');
    await h.tapText('Lịch trình, ghi chú hoặc ghim');
    await h.tapText('Chọn mục cần báo cáo');
    await h.tap(find.textContaining('Bờ hồ').last);
    await chooseReason(h);
    await h.enter('report.details', '   Ghi chú   ');
    await h.tapKey('report.send');
    expect(find.text('Thử lại sau'), findsOneWidget);
    expect(adapter.requests.single.path, '/trips/t1/reports');
    expect(adapter.requests.single.data, {
      'kind': 'item',
      'target_id': 'i1',
      'reason': 'harassment',
      'details': 'Ghi chú',
    });
    retry = true;
    await h.tapKey('report.send');
    expect(adapter.requests.last.data, adapter.requests.first.data);
    expect(find.text('PlanteraGo đã nhận báo cáo của bạn.'), findsOneWidget);
  });

  testWidgets('report an invitation without joining', (tester) async {
    final adapter = FakeAdapter((_) async => const FakeResponse(204));
    final h = setup(tester, adapter);
    await h.open('/trips/join?code=ABC234');
    await h.tapText('Báo cáo lời mời');
    await chooseReason(h);
    await h.tapKey('report.send');
    expect(adapter.requests.single.path, '/invites/report');
    expect(adapter.requests.single.data, {
      'trip_id': 't9',
      'code': 'ABC234',
      'reason': 'harassment',
      'details': '',
    });
  });

  testWidgets('report photo uses the exact object key', (tester) async {
    final adapter = FakeAdapter((_) async => const FakeResponse(204));
    final h = setup(tester, adapter);
    await h.open('/trips/t1');
    const ReportScreen(
      tripId: 't1',
      title: 'Báo cáo ảnh',
      kind: 'journal',
      targetId: 'j1',
      photoKey: 'second.jpg',
    ).open(tester.element(find.byKey(const Key('trip.report'))));
    await tester.pumpAndSettle();
    await chooseReason(h);
    await h.tapKey('report.send');
    expect(adapter.requests.single.data['photo_key'], 'second.jpg');
  });

  testWidgets('ban and lift a ban for just this trip', (tester) async {
    var banned = false;
    final adapter = FakeAdapter((req) async {
      if (req.method == 'GET') {
        return FakeResponse(200, [
          if (banned) {'user_id': 'u2', 'display_name': 'Bình'},
        ]);
      }
      banned = req.method == 'PUT';
      return const FakeResponse(204);
    });
    final h = setup(tester, adapter);
    await h.open('/trips/t1');
    await h.tapText('Nhóm');
    await h.tapKey('member.menu.u2');
    await h.tapText('Cấm tham gia lại');
    await h.tapText('Cấm tham gia');
    expect(adapter.requests.single.path, '/trips/t1/bans/u2');
    await h.tapText('Danh sách cấm tham gia');
    await h.tapText('Bỏ cấm');
    expect(find.text('Chưa cấm ai tham gia.'), findsOneWidget);
    expect(banned, isFalse);
  });

  testWidgets('personal block avoids removing a member', (tester) async {
    final adapter = FakeAdapter((_) async => const FakeResponse(204));
    final h = setup(tester, adapter);
    await h.open('/trips/t1');
    await h.tapText('Nhóm');
    await h.tapKey('member.menu.u2');
    await h.tapText('Chặn người dùng');
    await h.tapText('Chặn');
    expect(adapter.requests.first.path, '/trips/t1/blocks/u2');
    expect(adapter.requests.first.method, 'PUT');
    expect(h.location, '/trips/t1');
  });
}
