import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../map/markers.dart';
import '../map/route_overlay.dart';
import '../map/route_repository.dart';

import 'item_tile.dart';
import 'models.dart';
import 'trip_detail_controller.dart';

/// Day tabs ("Ngày 1 · T6 01/01") with each day's items as a vertical timeline.
class DayTimeline extends StatefulWidget {
  const DayTimeline({
    super.key,
    required this.detail,
    required this.initialIndex,
    required this.onDayChanged,
    required this.onItemTap,
    required this.onRefresh,
  });

  final TripDetail detail;
  final int initialIndex;
  final ValueChanged<int> onDayChanged;
  final void Function(Item item) onItemTap;
  final Future<void> Function() onRefresh;

  @override
  State<DayTimeline> createState() => _DayTimelineState();
}

class _DayTimelineState extends State<DayTimeline> with TickerProviderStateMixin {
  late TabController _tabs = _controller(widget.initialIndex);

  TabController _controller(int index) {
    final days = widget.detail.trip.days.length;
    return TabController(length: days, vsync: this, initialIndex: index.clamp(0, days - 1))
      ..addListener(() {
        if (!_tabs.indexIsChanging) widget.onDayChanged(_tabs.index);
      });
  }

  @override
  void didUpdateWidget(DayTimeline old) {
    super.didUpdateWidget(old);
    // The trip's dates changed (edited here or by someone else): rebuild the tabs.
    if (old.detail.trip.days.length != widget.detail.trip.days.length) {
      final index = _tabs.index;
      _tabs.dispose();
      _tabs = _controller(index);
      widget.onDayChanged(_tabs.index);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.detail.trip.days;
    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: TabBar.secondary(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            indicatorPadding: const EdgeInsets.symmetric(vertical: 4),
            indicator: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppColors.blue.withValues(alpha: 0.35)),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            dividerColor: Colors.transparent,
            labelColor: AppColors.blue,
            unselectedLabelColor: AppColors.textSecondary,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
            tabs: [
              for (var i = 0; i < days.length; i++) Tab(height: 38, text: dayLabel(i, days[i])),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              for (final day in days)
                RefreshIndicator(
                  onRefresh: widget.onRefresh,
                  child: _DayList(
                    tripId: widget.detail.trip.id,
                    day: day,
                    offline: widget.detail.offline,
                    items: widget.detail.itemsOn(day),
                    canEdit: widget.detail.canEdit,
                    onItemTap: widget.onItemTap,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayList extends ConsumerWidget {
  const _DayList({
    required this.tripId,
    required this.day,
    required this.offline,
    required this.items,
    required this.canEdit,
    required this.onItemTap,
  });

  final String tripId;
  final DateTime day;
  final bool offline;
  final List<Item> items;
  final bool canEdit;
  final void Function(Item item) onItemTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Travel time between consecutive places, when the day has at least two.
    final mode = ref.watch(travelModeProvider);
    final placed = items.where((i) => i.place != null).length;
    final route = offline || placed < 2
        ? null
        : ref.watch(routeProvider(routeKeyFor(tripId, day, mode, items))).value;
    final legs = {for (final leg in route?.legs ?? const <Leg>[]) leg.fromItemId: leg};
    if (items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 48),
          Center(
            child: Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle),
              child: const Icon(Icons.schedule, size: 36, color: AppColors.blue),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            canEdit
                ? 'Chưa có hoạt động nào. Bấm "Thêm mục" để bắt đầu.'
                : 'Chưa có hoạt động nào.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
          ),
        ],
      );
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 96),
      itemCount: items.length,
      itemBuilder: (context, i) => Column(
        children: [
          ItemTile(
            item: items[i],
            overlaps: items.any((other) => other.overlaps(items[i])),
            isLast: i == items.length - 1,
            onTap: () => onItemTap(items[i]),
          ),
          if (legs[items[i].id] case final leg?) LegRow(leg: leg, mode: mode),
        ],
      ),
    );
  }
}
