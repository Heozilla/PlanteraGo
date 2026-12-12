import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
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
        title: const Text('Chuyến đi'),
        actions: [
          IconButton(
            key: const Key('trips.join'),
            tooltip: 'Nhập mã phòng',
            icon: const Icon(Icons.vpn_key_outlined),
            onPressed: () => showJoinCodeDialog(context),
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
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
    Widget card(TripSummary trip) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TripCard(trip: trip, onTap: () => context.go('/trips/${trip.id}')),
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (current.isNotEmpty) ...[header('Sắp tới / Đang diễn ra'), ...current.map(card)],
        if (past.isNotEmpty) ...[header('Đã qua'), ...past.map(card)],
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
        const SizedBox(height: 48),
        Icon(Icons.travel_explore, size: 72, color: theme.colorScheme.primary),
        const SizedBox(height: 16),
        Text(
          'Chưa có chuyến đi nào',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Tạo chuyến đi mới rồi mời bạn bè, hoặc nhập mã phòng bạn được gửi.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => context.go('/trips/new'),
          icon: const Icon(Icons.add),
          label: const Text('Tạo chuyến đi'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => showJoinCodeDialog(context),
          icon: const Icon(Icons.vpn_key_outlined),
          label: const Text('Nhập mã phòng'),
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
