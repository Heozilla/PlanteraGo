import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../itinerary/item_form_sheet.dart';
import '../itinerary/item_tile.dart';
import '../itinerary/trip_detail_controller.dart';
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
    showItemForm(
      context,
      tripId: detail.trip.id,
      days: detail.trip.days,
      day: marker.item.day,
      item: marker.item,
    );
  }

  void _addAt(LatLng position) {
    final detail = widget.detail;
    final days = detail.trip.days;
    showItemForm(
      context,
      tripId: detail.trip.id,
      days: days,
      day: days[_dayIndex ?? 0],
      place: Place(name: 'Điểm đã ghim', lat: position.latitude, lng: position.longitude),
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
    final mode = ref.watch(travelModeProvider);
    final route = day == null || markers.length < 2
        ? null
        : ref.watch(routeProvider(routeKeyFor(detail.trip.id, day, mode, items)));
    final buildMap = ref.watch(mapViewBuilderProvider);

    return Column(
      children: [
        SizedBox(
          height: 52,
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
                  onSelected: (_) => setState(() => _dayIndex = null),
                ),
              ),
              for (var i = 0; i < days.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('map.day.$i'),
                    label: Text('Ngày ${i + 1}'),
                    selected: dayIndex == i,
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
                    myLocationEnabled: _myLocation,
                    focus: _focus,
                    onMarkerTap: _openItem,
                    onLongPress: detail.canEdit ? _addAt : null,
                  ),
                ),
              ),
              if (markers.isEmpty)
                Positioned(
                  left: 16,
                  // Leave room for the "Vị trí của tôi" button on the right.
                  right: 68,
                  top: 12,
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        detail.canEdit
                            ? 'Chưa có địa điểm nào. Nhấn giữ trên bản đồ hoặc thêm địa điểm '
                                  'vào mục lịch trình.'
                            : 'Chưa có địa điểm nào trong lịch trình.',
                      ),
                    ),
                  ),
                ),
              if (day != null && markers.length >= 2)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SegmentedButton<TravelMode>(
                        style: SegmentedButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.surface,
                        ),
                        segments: [
                          for (final m in TravelMode.values)
                            ButtonSegment(
                              value: m,
                              label: Text(m.label, key: Key('map.mode.${m.name}')),
                            ),
                        ],
                        selected: {mode},
                        onSelectionChanged: (s) =>
                            ref.read(travelModeProvider.notifier).select(s.first),
                      ),
                      const SizedBox(height: 8),
                      switch (route) {
                        AsyncData(:final value) => RouteSummaryCard(route: value, mode: mode),
                        AsyncError(:final error) => Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(
                              error is ApiError ? error.message : 'Không tính được tuyến đường',
                            ),
                          ),
                        ),
                        _ => const Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: Text('Đang tính tuyến đường…'),
                          ),
                        ),
                      },
                    ],
                  ),
                ),
              Positioned(
                right: 12,
                top: 12,
                child: FloatingActionButton.small(
                  key: const Key('map.myLocation'),
                  heroTag: 'map.myLocation',
                  tooltip: 'Vị trí của tôi',
                  onPressed: _locateMe,
                  child: const Icon(Icons.my_location),
                ),
              ),
            ],
          ),
        ),
        if (day != null && markers.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final m in markers)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(
                      child: Text('${m.label}. ${m.item.title}', key: Key('map.label.${m.label}')),
                    ),
                  ),
              ],
            ),
          ),
        if (day == null) const SizedBox(height: 4),
        if (day != null)
          Text(dayLabel(dayIndex!, day), style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
