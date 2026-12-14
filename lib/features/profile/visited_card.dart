import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../provinces/geo.dart';
import '../provinces/province_map.dart';
import '../provinces/provinces.dart';
import '../provinces/visited_controller.dart';

/// "Tôi" tab card: counter and a small map; opens the full map.
class VisitedProvincesCard extends ConsumerWidget {
  const VisitedProvincesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final shapes = ref.watch(provinceShapesProvider).value;
    final visited = ref.watch(visitedControllerProvider).value;
    final count = visited?.length ?? 0;
    final progress = (count / kProvinces.length).clamp(0.0, 1.0);
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.surface, AppColors.surfaceSoft],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadows,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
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
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: AppColors.blue.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.map_outlined, size: 17, color: AppColors.blue),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Tỉnh/thành đã đến',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      VisitedCounter(
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 7,
                          backgroundColor: AppColors.border,
                          valueColor: const AlwaysStoppedAnimation<Color>(AppColors.blue),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Chạm để mở bản đồ →',
                        style: TextStyle(
                          color: AppColors.blue,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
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
      ),
    );
  }
}
