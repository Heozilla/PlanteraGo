import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import 'route_repository.dart';

/// "12,4 km · 38 phút" with the travel mode.
class RouteSummaryCard extends StatelessWidget {
  const RouteSummaryCard({super.key, required this.route, required this.mode});

  final RouteSummary route;
  final TravelMode mode;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: const BoxDecoration(color: AppColors.surfaceSoft, shape: BoxShape.circle),
            child: Icon(modeIcon(mode), size: 16, color: AppColors.blue),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              '${formatDistance(route.distanceM)} · ${formatDuration(route.durationS)}'
              // VIETMAP has no walking profile: the motorbike route at walking speed.
              '${mode == TravelMode.walk ? ' (ước tính)' : ''}',
              key: const Key('route.summary'),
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
  }
}

IconData modeIcon(TravelMode mode) => switch (mode) {
  TravelMode.twoWheeler => Icons.two_wheeler,
  TravelMode.drive => Icons.directions_car,
  TravelMode.walk => Icons.directions_walk,
};

/// Travel time between two timeline items: "🛵 5 phút · 1,2 km".
class LegRow extends StatelessWidget {
  const LegRow({super.key, required this.leg, required this.mode});

  final Leg leg;
  final TravelMode mode;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 86, bottom: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: AppColors.surfaceSoft,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppColors.blue.withValues(alpha: 0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(modeIcon(mode), size: 14, color: AppColors.blue),
              const SizedBox(width: 5),
              Text(
                '${formatDuration(leg.durationS)} · ${formatDistance(leg.distanceM)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.blue,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
