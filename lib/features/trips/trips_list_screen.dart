import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/primary_button.dart';
import 'models.dart';
import 'trip_card.dart';
import 'trips_repository.dart';

/// The trips tab: upcoming/ongoing first, then past trips.
class TripsListScreen extends ConsumerWidget {
  const TripsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(tripsProvider);
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppColors.canvas,
        title: const Text(
          'Chuyến đi',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              key: const Key('trips.join'),
              tooltip: 'Nhập mã phòng',
              style: IconButton.styleFrom(
                backgroundColor: AppColors.surface,
                foregroundColor: AppColors.blue,
                side: const BorderSide(color: AppColors.border),
              ),
              icon: const Icon(Icons.vpn_key_outlined, size: 20),
              onPressed: () => showJoinCodeDialog(context),
            ),
          ),
        ],
      ),
      floatingActionButton: trips.value?.isNotEmpty == true
          ? FloatingActionButton.extended(
              key: const Key('trips.create'),
              onPressed: () => context.go('/trips/new'),
              icon: const Icon(Icons.add),
              label: const Text('Tạo chuyến đi'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(tripsProvider.future),
        child: switch (trips) {
          AsyncData(value: final list) when list.isEmpty => const _EmptyTrips(),
          AsyncData(value: final list) => _TripList(trips: list, today: today),
          AsyncError(:final error) => _ErrorList(
            message: error is ApiError ? error.message : 'Không tải được danh sách chuyến đi',
            onRetry: () => ref.invalidate(tripsProvider),
          ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

class _TripList extends StatelessWidget {
  const _TripList({required this.trips, required this.today});

  final List<TripSummary> trips;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final current = trips.where((t) => t.isCurrentOrUpcoming(today)).toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
    final past = trips.where((t) => !t.isCurrentOrUpcoming(today)).toList()
      ..sort((a, b) => b.endDate.compareTo(a.endDate));
    Widget header(String text, Color dotColor) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
    Widget card(TripSummary trip) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TripCard(trip: trip, onTap: () => context.go('/trips/${trip.id}')),
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
      children: [
        if (current.isNotEmpty) ...[
          header('Sắp tới / Đang diễn ra', AppColors.blue),
          ...current.map(card),
        ],
        if (past.isNotEmpty) ...[header('Đã qua', AppColors.textMuted), ...past.map(card)],
      ],
    );
  }
}

class _EmptyTrips extends StatelessWidget {
  const _EmptyTrips();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 40),
        Center(
          child: Container(
            width: 96,
            height: 96,
            decoration: const BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle),
            child: const Icon(Icons.travel_explore, size: 48, color: AppColors.blue),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Chưa có chuyến đi nào',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Tạo chuyến đi mới rồi mời bạn bè, hoặc nhập mã phòng bạn được gửi.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
        const SizedBox(height: 28),
        PrimaryButton(
          label: 'Tạo chuyến đi',
          icon: const Icon(Icons.add),
          onPressed: () => context.go('/trips/new'),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            onPressed: () => showJoinCodeDialog(context),
            icon: const Icon(Icons.vpn_key_outlined),
            label: const Text('Nhập mã phòng'),
          ),
        ),
      ],
    );
  }
}

class _ErrorList extends StatelessWidget {
  const _ErrorList({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 80),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Center(
          child: FilledButton.tonal(onPressed: onRetry, child: const Text('Thử lại')),
        ),
      ],
    );
  }
}

/// Asks for a 6-character room code, then opens the join screen with it.
Future<void> showJoinCodeDialog(BuildContext context) async {
  final router = GoRouter.of(context);
  final code = await showDialog<String>(context: context, builder: (_) => const _JoinCodeDialog());
  final clean = code?.trim().toUpperCase() ?? '';
  if (clean.isNotEmpty) {
    router.go(Uri(path: '/trips/join', queryParameters: {'code': clean}).toString());
  }
}

class _JoinCodeDialog extends StatefulWidget {
  const _JoinCodeDialog();

  @override
  State<_JoinCodeDialog> createState() => _JoinCodeDialogState();
}

class _JoinCodeDialogState extends State<_JoinCodeDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nhập mã phòng'),
      content: TextField(
        key: const Key('join.code'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        maxLength: 6,
        decoration: const InputDecoration(hintText: 'Ví dụ: ABC234', counterText: ''),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(
          key: const Key('join.go'),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('Tiếp tục'),
        ),
      ],
    );
  }
}
