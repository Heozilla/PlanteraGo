import 'dart:core' hide Symbol;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart' hide Visibility;

import '../../core/config.dart';
import '../../core/theme/app_colors.dart';
import 'markers.dart';

/// Everything a map needs to draw; the widget behind it is swappable (tests use a fake,
/// since the map is a native view).
class MapViewData {
  const MapViewData({
    required this.markers,
    required this.route,
    required this.myLocationEnabled,
    this.pins = const [],
    this.boundary = const [],
    this.fallbackBounds,
    this.focus,
    this.focusZoom = 14,
    this.onMarkerTap,
    this.onLongPress,
  });

  final List<MarkerSpec> markers;
  final List<LatLng> route;
  final bool myLocationEnabled;

  /// Plain pins (e.g. a place being chosen), not tied to an itinerary item.
  final List<LatLng> pins;

  /// Exterior polygon rings outlining the trip's selected province.
  final List<List<LatLng>> boundary;

  /// Camera bounds used when [focus], [markers], and [route] are all empty.
  final LatLngBounds? fallbackBounds;

  /// Move the camera here (e.g. the user's location) instead of fitting the markers.
  final LatLng? focus;

  /// How close to [focus]: 14 shows a neighbourhood, 16 the street around one address.
  final double focusZoom;
  final void Function(MarkerSpec marker)? onMarkerTap;
  final void Function(LatLng position)? onLongPress;
}

typedef MapViewBuilder = Widget Function(MapViewData data);

final mapViewBuilderProvider = Provider<MapViewBuilder>(
  (ref) =>
      (data) => VietmapView(data: data),
);

/// The bundled outline is simplified for the whole-country map; drawn over street-level detail it
/// cuts through towns. Show it only while the map frames the whole province (nothing to zoom to).
bool showProvinceBoundary(MapViewData d) =>
    d.boundary.isNotEmpty && d.markers.isEmpty && d.pins.isEmpty && d.focus == null;

/// Centre of Vietnam, shown when there is nothing to fit.
const vietnamCenter = LatLng(16.0, 106.5);

/// MapLibre map with VIETMAP tiles: numbered circles for items, plain pins, the route line.
class VietmapView extends StatefulWidget {
  const VietmapView({super.key, required this.data});

  final MapViewData data;

  @override
  State<VietmapView> createState() => _VietmapViewState();
}

class _VietmapViewState extends State<VietmapView> with WidgetsBindingObserver {
  MapLibreMapController? _controller;
  bool _styleReady = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// After a system dialog or another app covered the map, MapLibre can show a black surface until
  /// the next render; nudging the camera by an invisible amount forces one.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    Future<void>.delayed(const Duration(milliseconds: 300), () async {
      final controller = _controller;
      if (!mounted || controller == null || !_styleReady) return;
      try {
        await controller.moveCamera(CameraUpdate.zoomBy(0.0001));
        await controller.moveCamera(CameraUpdate.zoomBy(-0.0001));
      } on Object {
        // The map was disposed meanwhile.
      }
    });
  }

  @override
  void didUpdateWidget(VietmapView old) {
    super.didUpdateWidget(old);
    if (!_styleReady) return;
    // The trip screen rebuilds often (polling, route updates): redraw only what changed, since
    // clearing and re-adding every annotation on each rebuild keeps the map from rendering.
    if (_annotationsKey(old.data) != _annotationsKey(widget.data)) _drawAnnotations();
    List<LatLng> positions(MapViewData d) => d.markers.map((m) => m.position).toList();
    if (old.data.focus != widget.data.focus ||
        positions(old.data).toString() != positions(widget.data).toString() ||
        _boundsKey(old.data.fallbackBounds) != _boundsKey(widget.data.fallbackBounds)) {
      _moveCamera();
    }
  }

  static String _boundsKey(LatLngBounds? b) => b == null
      ? ''
      : '${b.southwest.latitude},${b.southwest.longitude}:${b.northeast.latitude},${b.northeast.longitude}';

  static String _annotationsKey(MapViewData d) => [
    for (final m in d.markers) '${m.item.id}:${m.label}:${m.position}:${m.color.toARGB32()}',
    '|',
    for (final p in d.pins) '$p',
    '|',
    for (final r in d.route) '$r',
    '|',
    if (showProvinceBoundary(d))
      '${d.boundary.length}:${d.boundary.first.isEmpty ? '' : d.boundary.first.first}',
  ].join(',');

  void _onCircleTapped(Circle circle) => _tapPin(circle.options.geometry, circle.data?['itemId']);

  void _onSymbolTapped(Symbol symbol) => _tapPin(symbol.options.geometry, symbol.data?['itemId']);

  void _tapPin(LatLng? point, Object? itemId) {
    if (!mounted) return;
    if (point != null) {
      _controller?.animateCamera(CameraUpdate.newLatLngZoom(point, 15));
    }
    final onTap = widget.data.onMarkerTap;
    if (itemId == null || onTap == null) return;
    for (final marker in widget.data.markers) {
      if (marker.item.id == itemId) onTap(marker);
    }
  }

  Future<void> _drawAnnotations() async {
    final controller = _controller;
    if (controller == null) return;
    final data = widget.data;
    await controller.clearFills();
    await controller.clearLines();
    await controller.clearCircles();
    await controller.clearSymbols();
    for (final ring in showProvinceBoundary(data) ? data.boundary : const <List<LatLng>>[]) {
      if (ring.length < 3) continue;
      await controller.addFill(
        FillOptions(geometry: [ring], fillColor: '#0066FA', fillOpacity: 0.07),
      );
      await controller.addLine(
        LineOptions(geometry: ring, lineColor: '#0066FA', lineWidth: 2, lineOpacity: 0.65),
      );
    }
    if (data.route.length > 1) {
      await controller.addLine(
        LineOptions(geometry: data.route, lineColor: '#0066FA', lineWidth: 5, lineOpacity: 0.85),
      );
    }
    for (final pin in data.pins) {
      await controller.addCircle(
        CircleOptions(
          geometry: pin,
          circleRadius: 9,
          circleColor: '#D93025',
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ),
      );
    }
    for (final m in data.markers) {
      await controller.addCircle(
        CircleOptions(
          geometry: m.position,
          circleRadius: 13,
          circleColor: hexColor(m.color),
          circleStrokeColor: '#FFFFFF',
          circleStrokeWidth: 2,
        ),
        {'itemId': m.item.id},
      );
      await controller.addSymbol(
        SymbolOptions(
          geometry: m.position,
          textField: m.label,
          fontNames: mapLabelFont,
          textSize: 13,
          textColor: '#FFFFFF',
        ),
        {'itemId': m.item.id},
      );
    }
  }

  void _moveCamera() {
    final controller = _controller;
    if (controller == null) return;
    final focus = widget.data.focus;
    if (focus != null) {
      controller.animateCamera(CameraUpdate.newLatLngZoom(focus, widget.data.focusZoom));
      return;
    }
    final points = [...widget.data.markers.map((m) => m.position), ...widget.data.route];
    if (points.isEmpty) {
      final b = widget.data.fallbackBounds;
      if (b != null) {
        controller.animateCamera(
          CameraUpdate.newLatLngBounds(b, left: 32, top: 32, right: 32, bottom: 32),
        );
      }
      return;
    }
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
        left: 56,
        top: 56,
        right: 56,
        bottom: 56,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.onCircleTapped.remove(_onCircleTapped);
    _controller?.onSymbolTapped.remove(_onSymbolTapped);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final fallback = data.fallbackBounds;
    final initialCamera = data.focus != null
        ? CameraPosition(target: data.focus!, zoom: data.focusZoom)
        : fallback != null
        ? CameraPosition(
            target: LatLng(
              (fallback.southwest.latitude + fallback.northeast.latitude) / 2,
              (fallback.southwest.longitude + fallback.northeast.longitude) / 2,
            ),
            zoom: 8.5,
          )
        : const CameraPosition(target: vietnamCenter, zoom: 5);
    return Stack(
      fit: StackFit.expand,
      children: [
        MapLibreMap(
          styleString: mapStyleUrl,
          // Later types draw on top: numbers (symbols) above their circles. The plugin's default puts
          // circles over symbols, hiding the marker numbers.
          annotationOrder: const [
            AnnotationType.fill,
            AnnotationType.line,
            AnnotationType.circle,
            AnnotationType.symbol,
          ],
          annotationConsumeTapEvents: const [AnnotationType.circle, AnnotationType.symbol],
          // The map takes every drag on it, so panning does not swipe the tabs (or close a sheet).
          gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new)},
          initialCameraPosition: initialCamera,
          myLocationEnabled: data.myLocationEnabled,
          compassEnabled: false,
          attributionEnabled: false,
          onMapCreated: (controller) {
            _controller = controller;
            controller.onCircleTapped.add(_onCircleTapped);
            controller.onSymbolTapped.add(_onSymbolTapped);
          },
          onStyleLoadedCallback: () {
            _styleReady = true;
            _drawAnnotations();
            _moveCamera();
          },
          onMapLongClick: data.onLongPress == null
              ? null
              : (point, coordinates) => data.onLongPress!(coordinates),
        ),
        Positioned(
          left: 8,
          bottom: 8,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xD9FFFFFF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                '© VIETMAP',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
