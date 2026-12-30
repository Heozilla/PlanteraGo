import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/map/location_service.dart';
import 'package:planterago/features/map/map_view.dart';
import 'package:planterago/features/map/markers.dart';
import 'package:planterago/features/map/route_repository.dart';
import 'package:planterago/features/provinces/geo.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository, itemJson;
import '../provinces/province_map_test.dart' show loadShapes;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

Map<String, dynamic> placedItem(String id, String start, double lat, {String kind = 'food'}) => {
  ...itemJson(id, start: start, kind: kind, title: 'Điểm $id'),
  'place': {
    'id': 'p$id',
    'google_place_id': 'g$id',
    'name': 'Nơi $id',
    'address': null,
    'lat': lat,
    'lng': 108.4,
    'primary_type': null,
  },
};

class FakeRouteRepository implements RouteRepository {
  final calls = <String>[];

  @override
  Future<RouteSummary> dayRoute(String tripId, DateTime day, TravelMode mode) async {
    calls.add(mode.api);
    return RouteSummary(
      distanceM: 12400,
      durationS: 2280,
      polyline: '_p~iF~ps|U_ulLnnqC_mqNvxq`@',
      legs: const [Leg(fromItemId: 'a', toItemId: 'b', distanceM: 12400, durationS: 2280)],
    );
  }
}

class FakeLocation implements LocationService {
  FakeLocation({this.grant = false});

  bool grant;
  int requests = 0;

  @override
  Future<bool> requestPermission() async {
    requests++;
    return grant;
  }

  @override
  Future<LatLng?> current() async => const LatLng(11.9, 108.4);
}

/// Renders map data as plain widgets so tests can see markers and the route.
Widget fakeMap(MapViewData data) => Column(
  children: [
    for (final m in data.markers) Text('marker ${m.label} ${m.item.title}'),
    Text('route points ${data.route.length}'),
    Text('my location ${data.myLocationEnabled}'),
    if (data.boundary.isNotEmpty) Text('boundary rings ${data.boundary.length}'),
    if (data.fallbackBounds != null)
      Text(
        'fallback ${data.fallbackBounds!.southwest.latitude.toStringAsFixed(1)}..'
        '${data.fallbackBounds!.northeast.latitude.toStringAsFixed(1)}',
      ),
    for (final p in data.pins)
      Text('pin ${p.latitude} focus ${data.focus?.latitude} z${data.focusZoom}'),
  ],
);

void main() {
  test('format_distance_and_duration_vietnamese', () {
    expect(formatDistance(850), '850 m');
    expect(formatDistance(12400), '12,4 km');
    expect(formatDistance(3000), '3 km');
    expect(formatDuration(2280), '38 phút');
    expect(formatDuration(3900), '1 giờ 5 phút');
    expect(formatDuration(7200), '2 giờ');
    expect(formatDuration(10), '1 phút');
  });

  test('route_polyline_decodes', () {
    final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(points, hasLength(3));
    expect(points.first.latitude, closeTo(38.5, 1e-9));
    expect(points.first.longitude, closeTo(-120.2, 1e-9));
    expect(points.last.latitude, closeTo(43.252, 1e-9));
    expect(points.last.longitude, closeTo(-126.453, 1e-9));
  });

  test('markers_numbered_in_day_order_and_coloured_by_kind', () {
    final items = [
      Item.fromJson(placedItem('late', '15:00', 11.95, kind: 'stay')),
      Item.fromJson(itemJson('noPlace', start: '10:00')),
      Item.fromJson(placedItem('early', '08:00', 11.91)),
      Item.fromJson({...placedItem('d2', '07:00', 11.99), 'day': '2027-01-02'}),
    ];

    final specs = buildMarkerSpecs(items);

    expect([for (final s in specs) '${s.item.id}:${s.label}'], ['early:1', 'late:2', 'd2:1']);
    expect(specs[0].color, ItemKind.food.color);
    expect(specs[1].color, ItemKind.stay.color);
    expect(hexColor(ItemKind.sightseeing.color), '#0066FA');
  });

  group('map tab', () {
    testWidgets('saved destination opens at the pin on the trip map and in the picker', (
      tester,
    ) async {
      final trip = tripJson()..['destination'] = {'name': 'Ghim hồ', 'lat': 11.94, 'lng': 108.43};
      final repo = FakeTripsRepository([trip]);
      late MapViewData map;
      final h = AppHarness(
        tester,
        overrides: [
          tripsRepositoryProvider.overrideWithValue(repo),
          itineraryRepositoryProvider.overrideWithValue(FakeItineraryRepository(trip: trip)),
          tripCacheProvider.overrideWithValue(MemoryTripCache()),
          mapViewBuilderProvider.overrideWithValue((data) {
            map = data;
            return fakeMap(data);
          }),
        ],
      );
      await h.open('/trips/t1');
      await h.tapText('Bản đồ');
      const pin = LatLng(11.94, 108.43);
      expect(map.focus, pin);
      expect(map.pins, [pin]);
      expect(map.focusZoom, greaterThanOrEqualTo(15));
      await h.go('/trips/t1/edit');
      await h.tapKey('trip.destination');
      expect(find.byKey(const Key('place.query')), findsNothing);
      expect(map.focus, pin);
      expect(map.pins, [pin]);
      expect(find.widgetWithText(TextField, 'Ghim hồ'), findsOneWidget);
      map.onLongPress!(const LatLng(11.94, 108.45));
      await tester.pumpAndSettle();
      await h.tapText('Dùng vị trí này');
      await h.tapKey('trip.save');
      expect(repo.updates.single['destination']['lng'], closeTo(108.45, 1e-9));
    });

    testWidgets('reopening an item pin takes priority over the trip destination', (tester) async {
      final trip = tripJson()..['destination'] = {'name': 'Khách sạn', 'lat': 11.94, 'lng': 108.43};
      final item = placedItem('a', '08:00', 11.91);
      item['place']['google_place_id'] = null;
      final h = AppHarness(
        tester,
        today: DateTime(2027, 1, 1),
        overrides: [
          tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([trip])),
          itineraryRepositoryProvider.overrideWithValue(
            FakeItineraryRepository(trip: trip, items: [item]),
          ),
          tripCacheProvider.overrideWithValue(MemoryTripCache()),
          mapViewBuilderProvider.overrideWithValue(fakeMap),
        ],
      );
      await h.open('/trips/t1');
      await h.tapText('Điểm a');
      await h.tapText('Nơi a');
      expect(find.text('pin 11.91 focus 11.91 z15.0'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Nơi a'), findsOneWidget);
      await h.tap(find.byTooltip('Tìm địa điểm khác'));
      expect(find.byKey(const Key('place.query')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('pin 11.91 focus 11.91 z15.0'), findsOneWidget);
    });

    late FakeRouteRepository routes;
    late FakeLocation location;

    AppHarness harness(WidgetTester tester) {
      routes = FakeRouteRepository();
      location = FakeLocation();
      return AppHarness(
        tester,
        today: DateTime(2026, 12, 20),
        overrides: [
          itineraryRepositoryProvider.overrideWithValue(
            FakeItineraryRepository(
              trip: tripJson(id: 't1'),
              items: [placedItem('a', '08:00', 11.91), placedItem('b', '10:00', 11.95)],
            ),
          ),
          tripCacheProvider.overrideWithValue(MemoryTripCache()),
          tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
          routeRepositoryProvider.overrideWithValue(routes),
          locationServiceProvider.overrideWithValue(location),
          mapViewBuilderProvider.overrideWithValue(fakeMap),
        ],
      );
    }

    testWidgets('item_form_shows_chosen_place_on_a_map', (tester) async {
      final h = harness(tester);
      await h.open('/trips/t1');
      await h.tapText('Điểm a');

      expect(find.byKey(const Key('place.preview')), findsOneWidget);
      expect(find.text('pin 11.91 focus 11.91 z15.0'), findsOneWidget);

      // Tapping the map opens it full screen on the same spot, with the place's name.
      await tester.tap(find.byKey(const Key('place.preview')));
      await tester.pumpAndSettle();
      expect(find.text('Ghim trên bản đồ'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Nơi a'), findsOneWidget);
      await h.tapText('Dùng vị trí này');
      expect(find.byKey(const Key('place.preview')), findsOneWidget);
      // A searched place stays searchable, even if MapLibre normalizes its longitude.
      await h.tapText('Nơi a');
      await h.tapKey('place.pin');
      expect(find.text('pin 11.91 focus 11.91 z15.0'), findsOneWidget);
    });

    testWidgets('mode_switch_refetches_route', (tester) async {
      final h = harness(tester);
      await h.open('/trips/t1');
      // The timeline shows the travel time between the two places.
      expect(find.text('38 phút · 12,4 km'), findsOneWidget);
      await h.tapText('Bản đồ');

      expect(find.text('marker 1 Điểm a'), findsOneWidget);
      expect(find.text('marker 2 Điểm b'), findsOneWidget);
      expect(find.byKey(const Key('route.summary')), findsNothing);

      await h.tapKey('map.day.0');
      expect(find.text('Xe máy'), findsOneWidget);
      expect(find.text('12,4 km · 38 phút'), findsOneWidget);
      expect(find.text('route points 3'), findsOneWidget);
      expect(routes.calls, ['TWO_WHEELER']);

      await h.tapText('Ô tô');
      expect(routes.calls, ['TWO_WHEELER', 'DRIVE']);
    });

    testWidgets('location_permission_only_requested_on_my_location_tap', (tester) async {
      final h = harness(tester);
      await h.open('/trips/t1');
      await h.tapText('Bản đồ');
      expect(location.requests, 0);

      // Tap directly: scrolling it "into view" would page the tabs away from the map.
      Future<void> tapMyLocation() async {
        await tester.tap(find.byKey(const Key('map.myLocation')));
        await tester.pumpAndSettle();
      }

      await tapMyLocation();
      expect(location.requests, 1);
      expect(find.text('Bạn chưa cho phép truy cập vị trí'), findsOneWidget);
      expect(find.text('my location false'), findsOneWidget);

      location.grant = true;
      await tapMyLocation();
      expect(find.text('my location true'), findsOneWidget);
    });

    testWidgets('empty_trip_map_and_pin_picker_zoom_to_selected_province_boundary', (tester) async {
      final shapes = loadShapes();
      final dakLak = shapes.boundaryOf('66')!;
      final expectedFallback =
          'fallback ${dakLak.bounds.southwest.latitude.toStringAsFixed(1)}..'
          '${dakLak.bounds.northeast.latitude.toStringAsFixed(1)}';
      final h = AppHarness(
        tester,
        today: DateTime(2026, 12, 20),
        overrides: [
          itineraryRepositoryProvider.overrideWithValue(
            FakeItineraryRepository(
              trip: tripJson(id: 't1', province: '66'),
              items: const [],
            ),
          ),
          tripCacheProvider.overrideWithValue(MemoryTripCache()),
          tripsRepositoryProvider.overrideWithValue(
            FakeTripsRepository([tripJson(id: 't1', province: '66')]),
          ),
          provinceShapesProvider.overrideWith((ref) async => shapes),
          mapViewBuilderProvider.overrideWithValue(fakeMap),
        ],
      );
      await h.open('/trips/t1');
      await h.tapText('Bản đồ');

      expect(find.text('boundary rings ${dakLak.rings.length}'), findsOneWidget);
      expect(find.text(expectedFallback), findsOneWidget);

      await h.tapText('Lịch trình');
      await h.tapKey('item.add');
      await h.tapKey('item.place');
      await h.tapKey('place.pin');

      expect(find.text('boundary rings ${dakLak.rings.length}'), findsOneWidget);
      expect(find.text(expectedFallback), findsOneWidget);
      expect(find.textContaining('pin '), findsNothing);
    });
  });
}
