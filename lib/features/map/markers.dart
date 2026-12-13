import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart' show Color;

import '../itinerary/models.dart';
import '../map/route_repository.dart';

/// "#RRGGBB" for map styles, from a Flutter colour.
String hexColor(Color color) {
  String two(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${two(color.r)}${two(color.g)}${two(color.b)}'.toUpperCase();
}

/// What to draw for one item on the map: its position and its number within its day.
class MarkerSpec {
  const MarkerSpec({
    required this.item,
    required this.label,
    required this.position,
    required this.color,
  });

  final Item item;

  /// "1", "2"… in time order within the item's day.
  final String label;
  final LatLng position;

  /// The item kind's colour.
  final Color color;
}

/// Markers for the items that have a place, numbered per day in time order.
List<MarkerSpec> buildMarkerSpecs(Iterable<Item> items) {
  final byDay = <DateTime, List<Item>>{};
  for (final item in items.where((i) => i.place != null)) {
    byDay.putIfAbsent(item.day, () => []).add(item);
  }
  final days = byDay.keys.toList()..sort();
  return [
    for (final day in days)
      for (final (index, item) in (byDay[day]!..sort(compareItems)).indexed)
        MarkerSpec(
          item: item,
          label: '${index + 1}',
          position: LatLng(item.place!.lat, item.place!.lng),
          color: item.kind.color,
        ),
  ];
}

/// Changes whenever the places of [items] (or their order) change; part of the route key.
String placesSignature(List<Item> items) => [
  for (final item in items.where((i) => i.place != null))
    '${item.place!.lat},${item.place!.lng},${item.startTime}',
].join('|');

/// The route key for one day of a trip.
RouteKey routeKeyFor(String tripId, DateTime day, TravelMode mode, List<Item> dayItems) =>
    (tripId: tripId, day: day, mode: mode, signature: placesSignature(dayItems));
