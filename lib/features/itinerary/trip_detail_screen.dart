import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/share.dart';
import '../../core/theme/app_colors.dart';
import '../provinces/provinces.dart';
import '../trips/trips_repository.dart';

import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;

import '../journal/journal_sheet.dart';
import '../journal/journal_tab.dart';
import '../expenses/expense_sheets.dart';
import '../export/trip_pdf.dart';
import '../expenses/expenses_tab.dart';
import '../map/trip_map_tab.dart';
import '../members/members_tab.dart';
import '../packing/packing_tab.dart';
import '../safety/report_screen.dart';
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
  bool _exporting = false;

  /// Builds the itinerary PDF from what is on screen (works offline) and opens the share sheet,
  /// where the user saves it to the phone or sends it to the group.
  Future<void> _exportPdf(TripDetail detail) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final fonts = await ref.read(pdfFontsProvider.future);
      final bytes = await buildTripPdf(detail, fonts);
      await ref
          .read(sharerProvider)
          .shareFile(bytes, name: tripPdfFileName(detail.trip.name), mimeType: 'application/pdf');
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text('Không tạo được file PDF, thử lại sau')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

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
      provinceCode: detail.trip.provinceCode,
    );
  }

  LatLng? _near(TripDetail detail) {
    final destination = detail.trip.destination;
    return destination == null ? null : LatLng(destination.lat, destination.lng);
  }

  Future<void> _addItem(TripDetail detail) async {
    final days = detail.trip.days;
    await showItemForm(
      context,
      tripId: widget.tripId,
      days: days,
      day: days[(_dayIndex ?? 0).clamp(0, days.length - 1)],
      near: _near(detail),
      provinceCode: detail.trip.provinceCode,
    );
  }

  Future<void> _addExpense(TripDetail detail) =>
      showExpenseForm(context, tripId: widget.tripId, defaultDate: ref.read(todayProvider));

  @override
  Widget build(BuildContext context) {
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
    return DefaultTabController(
      length: 6,
      child: Builder(builder: (context) => _scaffold(context, detail)),
    );
  }

  Widget _scaffold(BuildContext context, TripDetail detail) {
    final trip = detail.trip;
    final tabs = DefaultTabController.of(context);
    final province = kProvinceByCode[trip.provinceCode]?.shortName ?? trip.provinceCode;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              trip.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            Text(
              '${formatDateRange(trip.startDate, trip.endDate)} · $province',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        actions: [
          if (!detail.offline)
            IconButton(
              key: const Key('trip.report'),
              tooltip: 'Báo cáo chuyến đi',
              icon: const Icon(Icons.flag_outlined),
              onPressed: () => ReportScreen(
                tripId: trip.id,
                detail: detail,
                title: 'Báo cáo chuyến đi',
              ).open(context),
            ),
          IconButton(
            key: const Key('trip.exportPdf'),
            tooltip: 'Xuất PDF',
            onPressed: _exporting ? null : () => _exportPdf(detail),
            icon: _exporting
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.picture_as_pdf_outlined, color: AppColors.blue),
          ),
          if (detail.canEdit)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                key: const Key('trip.edit'),
                tooltip: 'Sửa chuyến đi',
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.surfaceSoft,
                  foregroundColor: AppColors.blue,
                ),
                onPressed: () => context.go('/trips/${trip.id}/edit'),
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2F6),
              borderRadius: BorderRadius.circular(999),
            ),
            child: TabBar(
              indicator: BoxDecoration(
                color: AppColors.blue,
                borderRadius: BorderRadius.circular(999),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              // Six labels share the pill: shrink-to-fit keeps every tab single-line.
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              dividerColor: Colors.transparent,
              labelColor: Colors.white,
              unselectedLabelColor: AppColors.textSecondary,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
              unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
              tabs: const [
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Lịch trình')),
                ),
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Bản đồ')),
                ),
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Đồ mang')),
                ),
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Chi tiêu')),
                ),
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Nhật ký')),
                ),
                Tab(
                  height: 36,
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text('Nhóm')),
                ),
              ],
            ),
          ),
        ),
      ),
      // Only on itinerary and expenses tabs: elsewhere it would cover content (the members' menus).
      floatingActionButton: detail.canEdit
          ? ListenableBuilder(
              listenable: tabs,
              builder: (context, _) {
                if (tabs.index == 0) {
                  return FloatingActionButton.extended(
                    key: const Key('item.add'),
                    onPressed: () => _addItem(detail),
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm mục'),
                  );
                }
                if (tabs.index == 3 && !detail.offline) {
                  return FloatingActionButton.extended(
                    key: const Key('expense.add'),
                    onPressed: () => _addExpense(detail),
                    icon: const Icon(Icons.add),
                    label: const Text('Thêm chi tiêu'),
                  );
                }
                if (tabs.index == 4 && !detail.offline) {
                  return FloatingActionButton.extended(
                    key: const Key('journal.add'),
                    onPressed: () => showJournalSheet(context, detail: detail),
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Viết nhật ký'),
                  );
                }
                return const SizedBox.shrink();
              },
            )
          : null,
      body: Column(
        children: [
          if (detail.offline)
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                color: Color(0xFFFFF7ED),
                border: Border(
                  top: BorderSide(color: Color(0xFFFED7AA)),
                  bottom: BorderSide(color: Color(0xFFFED7AA)),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: const Row(
                children: [
                  Icon(Icons.cloud_off, size: 18, color: AppColors.accentOrange),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Đang xem bản lưu tạm – không có mạng',
                      style: TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w500),
                    ),
                  ),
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
                PackingTab(detail: detail),
                ExpensesTab(detail: detail),
                JournalTab(detail: detail),
                MembersTab(detail: detail),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
