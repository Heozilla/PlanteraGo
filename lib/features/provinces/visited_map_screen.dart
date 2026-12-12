import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import 'geo.dart';
import 'province_map.dart';
import 'provinces.dart';
import 'visited_controller.dart';

/// Full-screen map: tap a province to mark or unmark it; pinch to zoom.
class VisitedMapScreen extends ConsumerWidget {
  const VisitedMapScreen({super.key});

  Future<void> _toggle(BuildContext context, WidgetRef ref, String code) async {
    final messenger = ScaffoldMessenger.of(context);
    final name = kProvinceByCode[code]?.shortName ?? code;
    final wasVisited = ref.read(visitedControllerProvider).value?.containsKey(code) ?? false;
    messenger.hideCurrentSnackBar();
    try {
      await ref.read(visitedControllerProvider.notifier).toggle(code);
      messenger.showSnackBar(
        SnackBar(
          content: Text(wasVisited ? 'Đã bỏ $name' : 'Đã đánh dấu $name'),
          duration: const Duration(seconds: 1),
        ),
      );
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shapes = ref.watch(provinceShapesProvider);
    final visited = ref.watch(visitedControllerProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Tỉnh/thành đã đến')),
      body: switch ((shapes, visited)) {
        (AsyncData(value: final map), AsyncData(value: final rows)) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  VisitedCounter(style: theme.textTheme.titleLarge),
                  const Spacer(),
                  Text('Chạm vào tỉnh để đánh dấu', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            Expanded(
              child: InteractiveViewer(
                maxScale: 6,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: ProvinceMap(
                    shapes: map,
                    visited: rows.keys.toSet(),
                    onTap: (code) => _toggle(context, ref, code),
                  ),
                ),
              ),
            ),
            if (rows.isNotEmpty)
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    for (final p in kProvinces.where((p) => rows.containsKey(p.code)))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Chip(
                          avatar: rows[p.code]!.source == 'trip'
                              ? const Icon(Icons.luggage, size: 16)
                              : null,
                          label: Text(p.shortName),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
        (AsyncError(:final error), _) || (_, AsyncError(:final error)) => _ErrorView(
          message: error is ApiError ? error.message : 'Không tải được bản đồ',
          onRetry: () => ref.invalidate(visitedControllerProvider),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Thử lại')),
        ],
      ),
    );
  }
}
