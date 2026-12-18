import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:planterago/features/map/map_view.dart';

void main() {
  const ring = [LatLng(10, 106), LatLng(10, 107), LatLng(11, 107)];

  MapViewData data({List<LatLng> pins = const [], LatLng? focus}) => MapViewData(
    markers: const [],
    route: const [],
    myLocationEnabled: false,
    boundary: const [ring],
    pins: pins,
    focus: focus,
  );

  test('province_outline_only_when_framing_the_whole_province', () {
    expect(showProvinceBoundary(data()), isTrue);
    // Zoomed to a pin or the user's location: the simplified outline would cut through streets.
    expect(showProvinceBoundary(data(pins: const [LatLng(10.3, 107.1)])), isFalse);
    expect(showProvinceBoundary(data(focus: const LatLng(10.3, 107.1))), isFalse);
  });
}
