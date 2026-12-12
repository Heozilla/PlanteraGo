import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../core/api/api_client.dart';
import '../../core/format.dart';

enum TravelMode {
  twoWheeler('TWO_WHEELER', 'Xe máy'),
  drive('DRIVE', 'Ô tô'),
  walk('WALK', 'Đi bộ');

  const TravelMode(this.api, this.label);

  final String api;
  final String label;
}

class Leg {
  const Leg({
    required this.fromItemId,
    required this.toItemId,
    required this.distanceM,
    required this.durationS,
  });

  final String fromItemId;
  final String toItemId;
  final int distanceM;
  final int durationS;

  factory Leg.fromJson(Map<String, dynamic> json) => Leg(
    fromItemId: json['from_item_id'] as String,
    toItemId: json['to_item_id'] as String,
    distanceM: json['distance_m'] as int,
    durationS: json['duration_s'] as int,
  );
}

class RouteSummary {
  const RouteSummary({
    required this.distanceM,
    required this.durationS,
    required this.legs,
    required this.polyline,
  });

  final int distanceM;
  final int durationS;
  final List<Leg> legs;

  /// Google encoded polyline; empty when the day has fewer than 2 places.
  final String polyline;

  bool get isEmpty => legs.isEmpty;

  factory RouteSummary.fromJson(Map<String, dynamic> json) => RouteSummary(
    distanceM: json['distance_m'] as int,
    durationS: json['duration_s'] as int,
    legs: [for (final l in json['legs'] as List) Leg.fromJson(l as Map<String, dynamic>)],
    polyline: json['polyline'] as String? ?? '',
  );
}

/// "850 m", "12,4 km".
String formatDistance(int meters) {
  if (meters < 1000) return '$meters m';
  final km = (meters / 100).round() / 10;
  final text = km == km.roundToDouble() ? km.toStringAsFixed(0) : km.toStringAsFixed(1);
  return '${text.replaceAll('.', ',')} km';
}

/// "38 phút", "1 giờ 5 phút", "2 giờ".
String formatDuration(int seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '${minutes < 1 ? 1 : minutes} phút';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours giờ' : '$hours giờ $rest phút';
}

/// Decodes Google's encoded polyline format.
List<LatLng> decodePolyline(String encoded) {
  final points = <LatLng>[];
  var index = 0;
  var lat = 0;
  var lng = 0;
  while (index < encoded.length) {
    for (var coordinate = 0; coordinate < 2; coordinate++) {
      var shift = 0;
      var result = 0;
      int byte;
      do {
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      final delta = (result & 1) != 0 ? ~(result >> 1) : result >> 1;
      if (coordinate == 0) {
        lat += delta;
      } else {
        lng += delta;
      }
    }
    points.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return points;
}

/// `/trips/{id}/days/{day}/route`. Throws [ApiError].
class RouteRepository {
  RouteRepository(this._dio);

  final Dio _dio;

  Future<RouteSummary> dayRoute(String tripId, DateTime day, TravelMode mode) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/trips/$tripId/days/${apiDate(day)}/route',
      queryParameters: {'mode': mode.api},
    );
    return RouteSummary.fromJson(response.data!);
  });
}

final routeRepositoryProvider = Provider<RouteRepository>(
  (ref) => RouteRepository(ref.watch(apiClientProvider)),
);

/// Key: trip, day, mode, and a signature of that day's places so edits refetch.
typedef RouteKey = ({String tripId, DateTime day, TravelMode mode, String signature});

/// Kept for the session once loaded: switching between the timeline and the map must not
/// fetch the same route again. The key changes whenever the day's places change.
final routeProvider = FutureProvider.autoDispose.family<RouteSummary, RouteKey>((ref, key) async {
  final route = await ref.watch(routeRepositoryProvider).dayRoute(key.tripId, key.day, key.mode);
  ref.keepAlive();
  return route;
});

/// The travel mode chosen on the map, shared with the timeline's leg times. Motorbike by
/// default, as most travellers in Vietnam ride one.
class TravelModeNotifier extends Notifier<TravelMode> {
  @override
  TravelMode build() => TravelMode.twoWheeler;

  void select(TravelMode mode) => state = mode;
}

final travelModeProvider = NotifierProvider<TravelModeNotifier, TravelMode>(TravelModeNotifier.new);
