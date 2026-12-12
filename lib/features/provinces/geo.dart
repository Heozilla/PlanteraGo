import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const provincesAsset = 'assets/geo/vn_provinces_34.json';

/// East of this longitude only the Hoàng Sa and Trường Sa archipelagos lie.
const _offshoreLng = 110.0;

/// Width correction for Vietnam's middle latitude, so the map is not stretched.
final _xScale = math.cos(16 * math.pi / 180);

/// Projects longitude/latitude to flat map units (x east, y down).
Offset project(double lng, double lat) => Offset(lng * _xScale, -lat);

/// Inverse of [project]: map units back to latitude/longitude.
({double lat, double lng}) unproject(Offset point) => (lat: -point.dy, lng: point.dx / _xScale);

/// A cluster of tiny islands drawn with a circle and label so it can be seen and tapped.
class Archipelago {
  const Archipelago(this.label, this.code, this.center, this.radius);

  final String label;
  final String code;
  final Offset center;
  final double radius;
}

/// Province outlines from the bundled GeoJSON, already projected.
class ProvinceShapes {
  ProvinceShapes._(this.paths, this.bounds, this.archipelagos, this._labels);

  /// Province code → outline in map units.
  final Map<String, Path> paths;
  final Rect bounds;
  final List<Archipelago> archipelagos;
  final Map<String, Offset> _labels;

  /// A point inside the province's main land area (map units), e.g. for a label.
  Offset labelPoint(String code) => _labels[code]!;

  /// A point inside the province's main land area as latitude/longitude, e.g. to bias a place
  /// search towards the trip's province. Null for an unknown code.
  ({double lat, double lng})? centerOf(String code) {
    final point = _labels[code];
    return point == null ? null : unproject(point);
  }

  factory ProvinceShapes.parse(String geojson) {
    final data = jsonDecode(geojson) as Map<String, dynamic>;
    final paths = <String, Path>{};
    final labels = <String, Offset>{};
    final offshore = <String, List<Offset>>{};
    Rect? bounds;
    for (final feature in data['features'] as List) {
      final code = (feature['properties'] as Map)['code'] as String;
      final geometry = feature['geometry'] as Map<String, dynamic>;
      final polygons = geometry['type'] == 'Polygon'
          ? [geometry['coordinates'] as List]
          : (geometry['coordinates'] as List).cast<List>();
      final path = Path()..fillType = PathFillType.evenOdd;
      List<Offset> largest = const [];
      for (final polygon in polygons) {
        for (final ring in polygon.cast<List>()) {
          final points = [
            for (final p in ring.cast<List>())
              project((p[0] as num).toDouble(), (p[1] as num).toDouble()),
          ];
          path.addPolygon(points, true);
          final isOffshore = ring.every((p) => ((p as List)[0] as num) >= _offshoreLng);
          if (isOffshore) {
            offshore.putIfAbsent(code, () => []).addAll(points);
          } else if (points.length > largest.length) {
            largest = points;
          }
        }
      }
      paths[code] = path;
      bounds = bounds == null ? path.getBounds() : bounds.expandToInclude(path.getBounds());
      labels[code] = _insidePoint(path, largest);
    }
    final archipelagos = [
      for (final entry in offshore.entries) _archipelago(entry.key, entry.value),
    ]..sort((a, b) => a.center.dy.compareTo(b.center.dy));
    return ProvinceShapes._(paths, bounds!, archipelagos, labels);
  }

  static Archipelago _archipelago(String code, List<Offset> points) {
    var rect = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      rect = rect.expandToInclude(Rect.fromPoints(p, p));
    }
    final label = code == '48' ? 'QĐ. Hoàng Sa' : (code == '56' ? 'QĐ. Trường Sa' : 'Quần đảo');
    return Archipelago(label, code, rect.center, rect.longestSide / 2 + 0.25);
  }

  /// The ring's centroid when it falls inside the province, else the nearest inside grid point.
  static Offset _insidePoint(Path path, List<Offset> ring) {
    final box = path.getBounds();
    final centroid = ring.isEmpty
        ? box.center
        : ring.reduce((a, b) => a + b) / ring.length.toDouble();
    if (path.contains(centroid)) return centroid;
    Offset? best;
    const steps = 24;
    for (var i = 1; i < steps; i++) {
      for (var j = 1; j < steps; j++) {
        final p = Offset(box.left + box.width * i / steps, box.top + box.height * j / steps);
        if (path.contains(p) &&
            (best == null || (p - centroid).distance < (best - centroid).distance)) {
          best = p;
        }
      }
    }
    return best ?? centroid;
  }
}

/// Fits the map into a widget of [size], keeping its proportions.
class MapLayout {
  MapLayout(ProvinceShapes shapes, Size size)
    : scale = math.min(size.width / shapes.bounds.width, size.height / shapes.bounds.height),
      _bounds = shapes.bounds,
      _size = size;

  final double scale;
  final Rect _bounds;
  final Size _size;

  Offset get _origin => Offset(
    (_size.width - _bounds.width * scale) / 2 - _bounds.left * scale,
    (_size.height - _bounds.height * scale) / 2 - _bounds.top * scale,
  );

  Offset toScreen(Offset map) => map * scale + _origin;

  Offset toMap(Offset screen) => (screen - _origin) / scale;
}

/// Loads the bundled outlines once. Reads bytes (not loadString) so large assets don't go
/// through an isolate, which also keeps widget tests simple.
final provinceShapesProvider = FutureProvider<ProvinceShapes>((ref) async {
  final bytes = await rootBundle.load(provincesAsset);
  return ProvinceShapes.parse(utf8.decode(bytes.buffer.asUint8List()));
});
