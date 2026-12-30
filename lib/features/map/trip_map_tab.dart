import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/theme/app_colors.dart';
import '../itinerary/item_form_sheet.dart';
import '../itinerary/item_tile.dart';
import '../itinerary/trip_detail_controller.dart';
import '../provinces/geo.dart';
import '../trips/models.dart';
import 'location_service.dart';
import 'map_view.dart';
import 'markers.dart';
import 'route_overlay.dart';
import 'route_repository.dart';

/// "Bản đồ" tab: every item with a place as a numbered marker, a day filter, and for a single
/// day the route between them with distance and time.
class TripMapTab extends ConsumerStatefulWidget {
  const TripMapTab({super.key, required this.detail});

  final TripDetail detail;

  @override
  ConsumerState<TripMapTab> createState() => _TripMapTabState();
}

class _TripMapTabState extends ConsumerState<TripMapTab> {
  /// null = all days.
  int? _dayIndex;
  bool _myLocation = false;
  LatLng? _focus;

  Future<void> _locateMe() async {
    final messenger = ScaffoldMessenger.of(context);
    final location = ref.read(locationServiceProvider);
    if (!await location.requestPermission()) {
      messenger.showSnackBar(const SnackBar(content: Text('Bạn chưa cho phép truy cập vị trí')));
      return;
    }
    final here = await location.current();
    if (!mounted) return;
    setState(() {
      _myLocation = true;
      _focus = here;
    });
  }

  void _openItem(MarkerSpec marker) {
    final detail = widget.detail;
    if (!detail.canEdit) {
      showItemDetails(context, marker.item);
      return;
    }
    final destination = detail.trip.destination;
    showItemForm(
      context,
      tripId: detail.trip.id,
      days: detail.trip.days,
      day: marker.item.day,
      item: marker.item,
      near: destination == null ? null : LatLng(destination.lat, destination.lng),
      provinceCode: detail.trip.provinceCode,
    );
  }

  void _addAt(LatLng position) {
    final detail = widget.detail;
    final days = detail.trip.days;
    final destination = detail.trip.destination;
    showItemForm(
      context,
      tripId: detail.trip.id,
      days: days,
      day: days[_dayIndex ?? 0],
      place: Place(name: 'Điểm đã ghim', lat: position.latitude, lng: position.longitude),
      near: destination == null ? null : LatLng(destination.lat, destination.lng),
      provinceCode: detail.trip.provinceCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final days = detail.trip.days;
    final dayIndex = _dayIndex?.clamp(0, days.length - 1);
    final day = dayIndex == null ? null : days[dayIndex];
    final items = day == null ? detail.items.values.toList() : detail.itemsOn(day);
    final markers = buildMarkerSpecs(items);
    final destination = detail.trip.destination;
    final pin = markers.isEmpty && destination != null
        ? LatLng(destination.lat, destination.lng)
        : null;
    final mode = ref.watch(travelModeProvider);
    final route = day == null || markers.length < 2
        ? null
        : ref.watch(routeProvider(routeKeyFor(detail.trip.id, day, mode, items)));
    final province = ref.watch(provinceShapesProvider).value?.boundaryOf(detail.trip.provinceCode);
    final buildMap = ref.watch(mapViewBuilderProvider);

    return Column(
      children: [
        Container(
          height: 54,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: const Key('map.day.all'),
                  label: const Text('Tất cả'),
                  selected: dayIndex == null,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _dayIndex = null;
                    _focus = null;
                  }),
                ),
              ),
              for (var i = 0; i < days.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('map.day.$i'),
                    label: Text('Ngày ${i + 1}'),
                    selected: dayIndex == i,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _dayIndex = i;
                      _focus = null;
                    }),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: buildMap(
                  MapViewData(
                    markers: markers,
                    route: route?.value == null ? const [] : decodePolyline(route!.value!.polyline),
                    boundary: province?.rings ?? const [],
                    fallbackBounds: province?.bounds,
                    myLocationEnabled: _myLocation,
                    pins: pin == null ? const [] : [pin],
                    focus: _focus ?? pin,
                    focusZoom: _focus == null && pin != null ? 15 : 14,
                    onMarkerTap: _openItem,
                    onLongPress: detail.canEdit ? _addAt : null,
                  ),
                ),
              ),
              if (markers.isEmpty && pin == null)
                Positioned(
                  left: 16,
                  // Leave room for the "Vị trí của tôi" button on the right.
                  right: 68,
                  top: 12,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.cardShadows,
                    ),
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      detail.canEdit
                          ? 'Chưa có địa điểm nào. Nhấn giữ trên bản đồ hoặc thêm địa điểm '
                                'vào mục lịch trình.'
                          : 'Chưa có địa điểm nào trong lịch trình.',
                      style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
                    ),
                  ),
                ),
              if (day != null && markers.length >= 2)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.border),
                      boxShadow: AppColors.cardShadows,
                    ),
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        switch (route) {
                          AsyncData(:final value) => RouteSummaryCard(route: value, mode: mode),
                          AsyncError(:final error) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                            child: Text(
                              error is ApiError ? error.message : 'Không tính được tuyến đường',
                              style: TextStyle(color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                          _ => const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                            child: Text(
                              'Đang tính tuyến đường…',
                              style: TextStyle(color: AppColors.textSecondary),
                            ),
                          ),
                        },
                        const SizedBox(height: 8),
                        SegmentedButton<TravelMode>(
                          style: SegmentedButton.styleFrom(
                            backgroundColor: AppColors.canvas,
                            selectedBackgroundColor: AppColors.blue,
                            selectedForegroundColor: Colors.white,
                            foregroundColor: AppColors.textSecondary,
                            side: const BorderSide(color: AppColors.border),
                          ),
                          showSelectedIcon: false,
                          segments: [
                            for (final m in TravelMode.values)
                              ButtonSegment(
                                value: m,
                                icon: Icon(modeIcon(m), size: 16),
                                label: Text(m.label, key: Key('map.mode.${m.name}')),
                              ),
                          ],
                          selected: {mode},
                          onSelectionChanged: (s) =>
                              ref.read(travelModeProvider.notifier).select(s.first),
                        ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                right: 12,
                top: 12,
                child: FloatingActionButton.small(
                  key: const Key('map.myLocation'),
                  heroTag: 'map.myLocation',
                  tooltip: 'Vị trí của tôi',
                  backgroundColor: AppColors.surface,
                  foregroundColor: AppColors.blue,
                  elevation: 4,
                  shape: const CircleBorder(),
                  onPressed: _locateMe,
                  child: const Icon(Icons.my_location),
                ),
              ),
            ],
          ),
        ),
        if (day != null && markers.isNotEmpty)
          Container(
            height: 48,
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              children: [
                for (final m in markers)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.canvas,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: m.color, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${m.label}. ${m.item.title}',
                            key: Key('map.label.${m.label}'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (day == null) const SizedBox(height: 4),
        if (day != null)
          Container(
            width: double.infinity,
            color: AppColors.surface,
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              dayLabel(dayIndex!, day),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: AppColors.textMuted),
            ),
          ),
      ],
    );
  }
}
