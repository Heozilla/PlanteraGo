import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'markers.dart';

/// Everything a map needs to draw; the widget behind it is swappable (tests use a fake,
/// since Google Maps is a native view).
class MapViewData {
  const MapViewData({
    required this.markers,
    required this.route,
    required this.myLocationEnabled,
    this.pins = const [],
    this.focus,
    this.onMarkerTap,
    this.onLongPress,
  });

  final List<MarkerSpec> markers;
  final List<LatLng> route;
  final bool myLocationEnabled;

  /// Plain pins (e.g. a place being chosen), not tied to an itinerary item.
  final List<LatLng> pins;

  /// Move the camera here (e.g. the user's location) instead of fitting the markers.
  final LatLng? focus;
  final void Function(MarkerSpec marker)? onMarkerTap;
  final void Function(LatLng position)? onLongPress;
}

typedef MapViewBuilder = Widget Function(MapViewData data);

final mapViewBuilderProvider = Provider<MapViewBuilder>(
  (ref) =>
      (data) => GoogleMapView(data: data),
);

/// Centre of Vietnam, shown when there is nothing to fit.
const vietnamCenter = LatLng(16.0, 106.5);

class GoogleMapView extends StatefulWidget {
  const GoogleMapView({super.key, required this.data});

  final MapViewData data;

  @override
  State<GoogleMapView> createState() => _GoogleMapViewState();
}

class _GoogleMapViewState extends State<GoogleMapView> {
  GoogleMapController? _controller;

  @override
  void didUpdateWidget(GoogleMapView old) {
    super.didUpdateWidget(old);
    List<LatLng> positions(MapViewData d) => d.markers.map((m) => m.position).toList();
    if (old.data.focus != widget.data.focus ||
        positions(old.data).toString() != positions(widget.data).toString()) {
      _moveCamera();
    }
  }

  void _moveCamera() {
    final controller = _controller;
    if (controller == null) return;
    final focus = widget.data.focus;
    if (focus != null) {
      controller.animateCamera(CameraUpdate.newLatLngZoom(focus, 14));
      return;
    }
    final points = [...widget.data.markers.map((m) => m.position), ...widget.data.route];
    if (points.isEmpty) return;
    if (points.length == 1) {
      controller.animateCamera(CameraUpdate.newLatLngZoom(points.first, 14));
      return;
    }
    var south = points.first.latitude, north = south;
    var west = points.first.longitude, east = west;
    for (final p in points) {
      south = p.latitude < south ? p.latitude : south;
      north = p.latitude > north ? p.latitude : north;
      west = p.longitude < west ? p.longitude : west;
      east = p.longitude > east ? p.longitude : east;
    }
    controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(southwest: LatLng(south, west), northeast: LatLng(north, east)),
        56,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    return GoogleMap(
      initialCameraPosition: const CameraPosition(target: vietnamCenter, zoom: 5),
      myLocationEnabled: data.myLocationEnabled,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      onMapCreated: (controller) {
        _controller = controller;
        _moveCamera();
      },
      onLongPress: data.onLongPress,
      markers: {
        for (final m in data.markers)
          Marker(
            markerId: MarkerId(m.item.id),
            position: m.position,
            icon: BitmapDescriptor.defaultMarkerWithHue(m.hue),
            infoWindow: InfoWindow(title: '${m.label}. ${m.item.title}'),
            onTap: data.onMarkerTap == null ? null : () => data.onMarkerTap!(m),
          ),
        for (final (i, pin) in data.pins.indexed)
          Marker(markerId: MarkerId('pin$i'), position: pin),
      },
      polylines: {
        if (data.route.length > 1)
          Polyline(
            polylineId: const PolylineId('route'),
            points: data.route,
            width: 5,
            color: const Color(0xFF0066FA),
          ),
      },
    );
  }
}
