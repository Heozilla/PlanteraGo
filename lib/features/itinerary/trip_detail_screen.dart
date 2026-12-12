import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../trips/trips_repository.dart';

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../map/trip_map_tab.dart';
import '../members/members_tab.dart';
import '../provinces/geo.dart';
import 'changes_poller.dart';
import 'day_timeline.dart';
import 'item_form_sheet.dart';
import 'models.dart';
import 'trip_detail_controller.dart';

/// A trip: day-by-day itinerary, map and members. Polls for others' changes every 15 s.
class TripDetailScreen extends ConsumerStatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  late final ChangesPoller _poller = ChangesPoller(onPoll: _poll);
  int? _dayIndex;
  bool _leaving = false;

  @override
  void dispose() {
    _poller.dispose();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      await ref.read(tripDetailProvider(widget.tripId).notifier).poll();
    } on TripGone {
      _kickOut();
    }
  }

  void _kickOut() {
    if (_leaving || !mounted) return;
    _leaving = true;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Bạn không còn ở trong chuyến đi này')));
    ref.invalidate(tripsProvider);
    context.go('/trips');
  }

  int _initialDay(TripDetail detail) {
    final today = ref.read(todayProvider);
    final index = detail.trip.days.indexOf(today);
    return index < 0 ? 0 : index;
  }

  Future<void> _openItem(TripDetail detail, Item item) async {
    if (!detail.canEdit) return showItemDetails(context, item);
    await showItemForm(
      context,
      tripId: widget.tripId,
      days: detail.trip.days,
      day: item.day,
      item: item,
      near: _near(detail),
    );
  }

  /// Where place searches look first: the trip's specific destination, else its province.
  LatLng? _near(TripDetail detail) {
    final destination = detail.trip.destination;
    if (destination != null) return LatLng(destination.lat, destination.lng);
    final center = ref.read(provinceShapesProvider).value?.centerOf(detail.trip.provinceCode);
    return center == null ? null : LatLng(center.lat, center.lng);
  }

  Future<void> _addItem(TripDetail detail) async {
    final days = detail.trip.days;
    await showItemForm(
      context,
      tripId: widget.tripId,
      days: days,
      day: days[(_dayIndex ?? 0).clamp(0, days.length - 1)],
      near: _near(detail),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(provinceShapesProvider); // loaded early for place-search bias (_near)
    final async = ref.watch(tripDetailProvider(widget.tripId));
    return switch (async) {
      AsyncData(value: final detail) => _loaded(detail),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  error is ApiError && (error.status == 403 || error.status == 404)
                      ? 'Bạn không ở trong chuyến đi này, hoặc chuyến đi đã bị xoá.'
                      : error is ApiError
                      ? error.message
                      : 'Không tải được chuyến đi',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: () => ref.invalidate(tripDetailProvider(widget.tripId)),
                  child: const Text('Thử lại'),
                ),
              ],
            ),
          ),
        ),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }

  Widget _loaded(TripDetail detail) {
    _dayIndex ??= _initialDay(detail);
    final trip = detail.trip;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(trip.name, overflow: TextOverflow.ellipsis),
          actions: [
            if (detail.canEdit)
              IconButton(
                key: const Key('trip.edit'),
                tooltip: 'Sửa chuyến đi',
                onPressed: () => context.go('/trips/${trip.id}/edit'),
                icon: const Icon(Icons.edit_outlined),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Lịch trình'),
              Tab(text: 'Bản đồ'),
              Tab(text: 'Thành viên'),
            ],
          ),
        ),
        floatingActionButton: detail.canEdit
            ? FloatingActionButton.extended(
                key: const Key('item.add'),
                onPressed: () => _addItem(detail),
                icon: const Icon(Icons.add),
                label: const Text('Thêm mục'),
              )
            : null,
        body: Column(
          children: [
            if (detail.offline)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.tertiaryContainer,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: const Row(
                  children: [
                    Icon(Icons.cloud_off, size: 18),
                    SizedBox(width: 8),
                    Expanded(child: Text('Đang xem bản lưu tạm – không có mạng')),
                  ],
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  DayTimeline(
                    detail: detail,
                    initialIndex: _dayIndex!,
                    onDayChanged: (i) => _dayIndex = i,
                    onItemTap: (item) => _openItem(detail, item),
                    onRefresh: _poller.pollNow,
                  ),
                  TripMapTab(detail: detail),
                  MembersTab(detail: detail),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
