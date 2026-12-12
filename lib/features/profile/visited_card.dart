import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../provinces/geo.dart';
import '../provinces/province_map.dart';
import '../provinces/visited_controller.dart';

/// "Tôi" tab card: counter and a small map; opens the full map.
class VisitedProvincesCard extends ConsumerWidget {
  const VisitedProvincesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final shapes = ref.watch(provinceShapesProvider).value;
    final visited = ref.watch(visitedControllerProvider).value;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('me.provinces'),
        onTap: () => context.go('/me/provinces'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.map_outlined, color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text('Tỉnh/thành đã đến', style: theme.textTheme.titleMedium),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    VisitedCounter(style: theme.textTheme.headlineSmall),
                    const SizedBox(height: 4),
                    Text('Chạm để mở bản đồ', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              SizedBox(
                width: 96,
                height: 150,
                child: shapes == null
                    ? null
                    : ProvinceMap(shapes: shapes, visited: visited?.keys.toSet() ?? const {}),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
